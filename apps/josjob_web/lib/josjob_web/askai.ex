defmodule JosjobWeb.Askai do
  @moduledoc "Authenticated AskAI orchestration with citations and a final access check."
  alias JosjobRag.Askai.{CareerContext, Evidence, LearningContext, RequestLimit, Sources}
  @filters ~w(q location industry employment_type work_mode)

  def ask(user, params) do
    deadline = System.monotonic_time(:millisecond) + 30_000

    with true <- Sources.enabled?(),
         {:ok, request} <- validate(params),
         {:ok, :ok} <- RequestLimit.acquire(user, request.id, request) do
      try do
        task =
          Task.Supervisor.async_nolink(JosjobRag.Askai.Tasks, fn -> answer(user, request) end)

        case Task.yield(task, max(deadline - System.monotonic_time(:millisecond), 0)) ||
               Task.shutdown(task, :brutal_kill) do
          {:ok, result} -> result
          _ -> {:error, :unavailable}
        end
      after
        RequestLimit.release(user, request.id)
      end
    else
      false -> {:error, :disabled}
      error -> error
    end
  rescue
    _ -> {:error, :unavailable}
  end

  def validate(%{"request_id" => id, "question" => question, "context" => context} = params)
      when is_binary(question) and is_map(context) do
    allowed =
      if context["mode"] == "learning",
        do: ~w(mode course_id class_id),
        else: ~w(mode job_id include_my_cv filters)

    filters = Map.get(context, "filters", %{})

    valid_context? =
      context["mode"] in ["learning", "career"] and Map.keys(context) -- allowed == [] and
        (context["mode"] != "learning" or uuid?(context["course_id"])) and
        Enum.all?(~w(class_id job_id), &(is_nil(context[&1]) or uuid?(context[&1]))) and
        Map.get(context, "include_my_cv", false) in [true, false] and is_map(filters) and
        Map.keys(filters) -- @filters == [] and
        Enum.all?(Map.values(filters), &(is_binary(&1) and byte_size(&1) <= 240))

    if uuid?(id) and valid_context? and String.valid?(question) and
         String.length(String.trim(question)) in 1..2_000 and
         Map.keys(params) -- ~w(request_id question context) == [] do
      {:ok, %{id: elem(Ecto.UUID.cast(id), 1), question: String.trim(question), context: context}}
    else
      {:error, :invalid_params}
    end
  end

  def validate(_), do: {:error, :invalid_params}
  defp uuid?(id), do: match?({:ok, _}, Ecto.UUID.cast(id))

  defp answer(user, request) do
    started = System.monotonic_time(:millisecond)

    result =
      with {:ok, context} <- load(user, request) do
        generate(user, request, context)
      end

    data =
      case result do
        {:ok, data} -> data
        _ -> %{}
      end

    :telemetry.execute(
      [:josjob, :askai, :question],
      %{
        duration_ms: System.monotonic_time(:millisecond) - started,
        citation_count: length(Map.get(data, :citations, []))
      },
      %{
        request_id: request.id,
        mode: request.context["mode"],
        provider: data[:provider],
        model: data[:model],
        retrieval_method: data[:retrieval_method],
        status: if(match?({:ok, _}, result), do: :ok, else: :error)
      }
    )

    result
  rescue
    _ -> {:error, :unavailable}
  end

  defp load(user, request) do
    if request.context["mode"] == "learning",
      do: LearningContext.load(user, request.context, request.question),
      else: CareerContext.load(user, request.context, request.question)
  end

  defp generate(_user, request, %{evidence: []} = context),
    do: {:ok, response(request, context, nil, [])}

  defp generate(user, request, context) do
    generator = Application.get_env(:josjob_web, :askai_answerer, JosjobAi.Askai.Answerer)
    generated = generator.generate(request.question, context.evidence)

    if current?(user, request, context.evidence) do
      case generated do
        {:ok, answer} ->
          {:ok, response(request, context, answer, validate_citations(answer, context.evidence))}

        _ ->
          {:error, {:provider_unavailable, Enum.map(context.evidence, &Evidence.public/1)}}
      end
    else
      {:error, :stale_context}
    end
  end

  def current?(user, request, evidence) do
    if request.context["mode"] == "learning" do
      LearningContext.current?(user, request.context, evidence)
    else
      case CareerContext.load(user, request.context, request.question) do
        {:ok, current} ->
          Enum.all?(evidence, fn item ->
            Enum.any?(
              current.evidence,
              &(&1.kind == item.kind and &1.source_id == item.source_id and
                  &1.revision == item.revision)
            )
          end)

        _ ->
          false
      end
    end
  end

  def validate_citations(%{status: "answered", answer: answer, citation_ids: ids}, evidence)
      when is_binary(answer) and is_list(ids) do
    inline =
      Regex.scan(~r/\[(S\d+)\]/, answer, capture: :all_but_first) |> List.flatten() |> Enum.uniq()

    allowed = Enum.map(evidence, & &1.id)

    if ids != [] and Enum.sort(inline) == Enum.sort(Enum.uniq(ids)) and
         Enum.all?(ids, &(&1 in allowed)), do: Enum.filter(evidence, &(&1.id in ids)), else: []
  end

  def validate_citations(_, _), do: []

  defp response(request, context, generated, citations) do
    answered? = citations != []

    %{
      request_id: request.id,
      mode: request.context["mode"],
      status: if(answered?, do: "answered", else: "insufficient_context"),
      answer:
        if(answered?,
          do: generated.answer,
          else:
            "I couldn't find enough evidence in your available sources. Try a more specific question or choose another context."
        ),
      citations: Enum.map(citations, &Evidence.public/1),
      retrieval_method: context.retrieval_method,
      cv_context: context.cv_context,
      provider: generated && generated.provider,
      model: generated && generated.model
    }
  end
end

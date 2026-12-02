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
    clarification = params["clarification_for"]

    valid_clarification? =
      is_nil(clarification) or
        (is_binary(clarification) and String.valid?(clarification) and
           String.length(String.trim(clarification)) in 1..4_000)

    valid_context? =
      context["mode"] in ["learning", "career"] and Map.keys(context) -- allowed == [] and
        (context["mode"] != "learning" or uuid?(context["course_id"])) and
        Enum.all?(~w(class_id job_id), &(is_nil(context[&1]) or uuid?(context[&1]))) and
        Map.get(context, "include_my_cv", false) in [true, false] and is_map(filters) and
        Map.keys(filters) -- @filters == [] and
        Enum.all?(Map.values(filters), &(is_binary(&1) and byte_size(&1) <= 240))

    if uuid?(id) and valid_context? and valid_clarification? and String.valid?(question) and
         String.length(String.trim(question)) in 1..2_000 and
         Map.keys(params) -- ~w(request_id question context clarification_for) == [] do
      {:ok,
       %{
         id: elem(Ecto.UUID.cast(id), 1),
         question: String.trim(question),
         context: context,
         clarification_for: if(clarification, do: String.trim(clarification))
       }}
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
      do: LearningContext.load(user, request.context, lookup_question(request)),
      else: CareerContext.load(user, request.context, lookup_question(request))
  end

  defp generate(_user, %{context: %{"mode" => "learning"}} = request, %{evidence: []} = context),
    do: {:ok, response(request, context, nil, [])}

  defp generate(user, request, context) do
    generator = Application.get_env(:josjob_web, :askai_answerer, JosjobAi.Askai.Answerer)

    question = generation_question(request)
    generated = generate_answer(generator, question, context.evidence)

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

  defp generation_question(request) do
    original = request.clarification_for

    message =
      if original do
        "Original request:\n#{original}\n\nUser's clarification reply:\n#{request.question}"
      else
        request.question
      end

    roles =
      if request.context["mode"] == "career" do
        JosjobRag.CategoryRanking.categories(%{title: lookup_question(request), requirements: []})
      else
        []
      end

    %{
      message: message,
      latest_message: request.question,
      clarification_for: original,
      role_families: roles,
      mode: request.context["mode"],
      selected_job: not is_nil(request.context["job_id"])
    }
  end

  defp generate_answer(generator, question, evidence) do
    result = generator.generate(question, evidence)

    if repeats_supplied_role?(result, question) do
      retried = generator.generate(Map.put(question, :retry_role_clarification, true), evidence)

      if repeats_supplied_role?(retried, question),
        do: {:error, :provider_unavailable},
        else: retried
    else
      result
    end
  end

  defp repeats_supplied_role?({:ok, %{status: "needs_clarification", answer: answer}}, question) do
    question.clarification_for != nil and question.role_families != [] and
      not Regex.match?(~r/\b(?:not|no|don't|dont|bukan|tidak|belum)\b/iu, question.latest_message) and
      Regex.match?(
        ~r/\b(?:which|what)\s+(?:specific\s+)?(?:role|position)|\brole\b.*\b(?:explore|interested)\b|\b(?:peran|posisi|bidang|karier)\b.*\b(?:apa|mana)\b/iu,
        answer
      )
  end

  defp repeats_supplied_role?(_, _), do: false

  def current?(user, request, evidence) do
    if request.context["mode"] == "learning" do
      LearningContext.current?(user, request.context, evidence)
    else
      case CareerContext.load(user, request.context, lookup_question(request)) do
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
      Regex.scan(~r/\[((?:S\d+)(?:\s*,\s*S\d+)*)\]/, answer, capture: :all_but_first)
      |> List.flatten()
      |> Enum.flat_map(&Regex.scan(~r/S\d+/, &1))
      |> List.flatten()
      |> Enum.uniq()

    allowed = Enum.map(evidence, & &1.id)

    if ids != [] and Enum.sort(inline) == Enum.sort(Enum.uniq(ids)) and
         Enum.all?(ids, &(&1 in allowed)), do: Enum.filter(evidence, &(&1.id in ids)), else: []
  end

  def validate_citations(_, _), do: []

  defp lookup_question(request),
    do:
      Enum.join(
        Enum.reject([request.question, Map.get(request, :clarification_for)], &is_nil/1),
        " "
      )

  defp clarification?(%{status: "needs_clarification", answer: answer, citation_ids: []})
       when is_binary(answer) do
    String.length(String.trim(answer)) in 1..600 and
      not Regex.match?(~r/https?:|www\.|\[S\d+\]/iu, answer)
  end

  defp clarification?(_), do: false

  defp response(request, context, generated, citations) do
    answered? = citations != []
    clarification? = clarification?(generated)

    %{
      request_id: request.id,
      mode: request.context["mode"],
      status:
        cond do
          answered? -> "answered"
          clarification? -> "needs_clarification"
          true -> "insufficient_context"
        end,
      answer:
        if(answered? or clarification?,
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

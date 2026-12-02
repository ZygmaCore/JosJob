defmodule JosjobWeb.Api.AskaiController do
  use JosjobWeb, :controller
  alias JosjobRag.Askai.Sources

  def create(conn, params) do
    case JosjobWeb.Askai.ask(conn.assigns.current_user, params) do
      {:ok, data} -> json(conn, %{data: data})
      {:error, reason} -> error(conn, reason)
    end
  end

  def source(conn, %{"id" => id, "course_id" => course_id} = params) do
    with true <- Sources.enabled?(),
         {:ok, context} <-
           JosjobLrn.Materials.context(conn.assigns.current_user, course_id, params["class_id"]),
         doc when not is_nil(doc) <- Enum.find(context.documents, &(&1.id == id)),
         :ok <- JosjobRag.Askai.DocumentText.allowed_url(doc.url) do
      json(conn, %{data: %{title: doc.title, url: doc.url}})
    else
      _ -> error(conn, :not_found)
    end
  end

  def source(conn, _), do: error(conn, :not_found)

  def reindex(conn, %{"id" => id}) do
    user = conn.assigns.current_user

    with true <- Sources.enabled?(),
         %{course_id: course_id} = doc when not is_nil(course_id) <-
           JosjobDoc.Documents.get_document(id),
         true <- JosjobLrn.Materials.manage?(user, doc),
         {:ok, _} <- Sources.ensure([doc]),
         {:ok, _} <- Sources.requeue(doc) do
      conn |> put_status(:accepted) |> json(%{data: %{status: "queued"}})
    else
      _ -> error(conn, :not_found)
    end
  end

  defp error(conn, {:provider_unavailable, sources}),
    do:
      conn
      |> put_status(:service_unavailable)
      |> json(%{error: "provider_unavailable", sources: sources})

  defp error(conn, {:answer_unavailable, sources}),
    do:
      conn
      |> put_status(:service_unavailable)
      |> json(%{error: "answer_unavailable", sources: sources})

  defp error(conn, reason) do
    status =
      case reason do
        :not_found ->
          404

        reason when reason in [:invalid_params, :unsupported_materials] ->
          422

        reason
        when reason in [:indexing, :stale_context, :request_in_progress, :idempotency_conflict] ->
          409

        :rate_limited ->
          429

        _ ->
          503
      end

    code =
      if status == 503 and reason not in [:disabled, :provider_unavailable, :index_failed],
        do: :unavailable,
        else: reason

    conn |> put_status(status) |> json(%{error: to_string(code)})
  end
end

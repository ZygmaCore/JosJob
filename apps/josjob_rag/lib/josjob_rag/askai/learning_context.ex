defmodule JosjobRag.Askai.LearningContext do
  @moduledoc "Authorization precedes retrieval and is repeated before delivering an answer."
  alias JosjobRag.Askai.{Embeddings, Evidence, Sources}

  def load(user, context, question) do
    with {:ok, admitted} <-
           JosjobLrn.Materials.context(user, context["course_id"], context["class_id"]),
         {:ok, states} <- Sources.ensure(admitted.documents) do
      {vector, space} =
        case Embeddings.embed(question, :query) do
          {:ok, vector, space} -> {vector, space}
          _ -> {nil, "lexical:v1"}
        end

      passages = Sources.passages(admitted.documents, question, vector, space)

      evidence =
        passages
        |> Enum.group_by(& &1["document_id"])
        |> Enum.flat_map(fn {_id, chunks} -> Enum.take(chunks, 2) end)
        |> Enum.sort_by(&{-(&1["lexical"] || 0), -(&1["semantic"] || 0), &1["chunk_id"]})
        |> Enum.map(fn chunk ->
          route = "/api/askai/sources/#{chunk["document_id"]}?course_id=#{context["course_id"]}"

          route =
            if context["class_id"], do: route <> "&class_id=#{context["class_id"]}", else: route

          Evidence.new(
            "document",
            chunk["document_id"],
            chunk["title"],
            chunk["content"],
            route,
            {chunk["document_revision"], chunk["version_id"]}
          )
          |> Map.put(:version_id, chunk["version_id"])
          |> Map.put(:document_revision, chunk["document_revision"])
        end)
        |> Evidence.bound()

      cond do
        evidence == [] and
            Enum.any?(states, &(&1["status"] in ["queued", "extracting", "embedding"])) ->
          {:error, :indexing}

        evidence == [] and Enum.any?(states, &(&1["status"] == "failed")) ->
          {:error, :index_failed}

        evidence == [] and states != [] and Enum.all?(states, &(&1["status"] == "unsupported")) ->
          {:error, :unsupported_materials}

        true ->
          {:ok,
           %{
             evidence: evidence,
             retrieval_method: if(vector, do: "hybrid", else: "lexical"),
             cv_context: "off"
           }}
      end
    end
  end

  def current?(user, context, evidence) do
    with {:ok, admitted} <-
           JosjobLrn.Materials.context(user, context["course_id"], context["class_id"]) do
      Enum.all?(evidence, fn item ->
        Enum.any?(
          admitted.documents,
          &(&1.id == item.source_id and Sources.revision(&1) == item.document_revision)
        ) and
          Sources.query!(
            "SELECT id FROM askai_sources WHERE document_id::text = $1 AND active_version_id::text = $2 AND status = 'ready'",
            [item.source_id, item.version_id]
          ) != []
      end)
    else
      _ -> false
    end
  end
end

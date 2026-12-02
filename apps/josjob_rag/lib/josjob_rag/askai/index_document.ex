defmodule JosjobRag.Askai.IndexDocument do
  @moduledoc "Idempotent Oban indexing of canonical course documents."
  use Oban.Worker,
    queue: :default,
    max_attempts: 3,
    unique: [
      period: 300,
      keys: [:document_id],
      states: [:available, :scheduled, :executing, :retryable]
    ]

  alias JosjobRag.Askai.{Chunker, DocumentText, Embeddings, Sources}

  @impl true
  def perform(%Oban.Job{args: %{"document_id" => id}}) do
    if Sources.enabled?() do
      case JosjobDoc.Documents.get_document(id) do
        %{course_id: course_id} = doc when not is_nil(course_id) -> index(doc)
        _ -> :ok
      end
    else
      :ok
    end
  end

  def index(doc, opts \\ []) do
    if Sources.ready?(doc), do: :ok, else: do_index(doc, opts)
  rescue
    _ ->
      Sources.status(doc.id, "failed", "index_failed")
      {:error, :index_failed}
  end

  defp do_index(doc, opts) do
    extractor = Keyword.get(opts, :extractor, DocumentText)
    embeddings = Keyword.get(opts, :embeddings, Embeddings)
    Sources.status(doc.id, "extracting")

    result =
      with {:ok, text} <- extractor.extract(doc),
           true <-
             String.valid?(text) and String.trim(text) != "" and String.length(text) <= 500_000,
           chunks when chunks != [] <- Chunker.split(text),
           :ok <- Sources.status(doc.id, "embedding"),
           {:ok, vectors, space} <- embed(chunks, doc.title, embeddings),
           {:ok, _version} <- Sources.store(doc, chunks, vectors, space) do
        :ok
      else
        false -> {:error, :empty_text}
        error -> error
      end

    case result do
      :ok ->
        :ok

      {:error, reason}
      when reason in [:unsupported, :unsupported_url, :empty_text, :no_content_found] ->
        Sources.status(doc.id, "unsupported", to_string(reason))
        :ok

      {:error, :stale_source} ->
        :ok

      _ ->
        Sources.status(doc.id, "failed", "index_failed")
        {:error, :index_failed}
    end
  end

  defp embed(chunks, title, module) do
    if Sources.pipeline() == "lexical:v1" do
      {:ok, List.duplicate(nil, length(chunks)), "lexical:v1"}
    else
      Enum.reduce_while(chunks, {:ok, [], module.space()}, fn chunk, {:ok, vectors, space} ->
        case module.embed(chunk.content, :document, title) do
          {:ok, vector, ^space} -> {:cont, {:ok, vectors ++ [vector], space}}
          _ -> {:halt, {:error, :embedding_unavailable}}
        end
      end)
    end
  end
end

defmodule JosjobRag.Askai.Embeddings do
  @moduledoc "AskAI retrieval embeddings, isolated from CV ranking's embedding configuration."
  def config, do: Application.get_env(:josjob_rag, :askai_embeddings, [])
  def space, do: "gemini:#{config()[:model] || "gemini-embedding-2"}:1536:retrieval-v1"

  def embed(text, purpose, title \\ "none") do
    c = config()

    if is_binary(c[:api_key]) and c[:api_key] != "" do
      model = c[:model] || "gemini-embedding-2"
      text = String.slice(text, 0, 5_000)
      embedding2? = String.starts_with?(model, "gemini-embedding-2")

      formatted =
        if purpose == :query,
          do: "task: question answering | query: #{text}",
          else: "title: #{title} | text: #{text}"

      body = %{
        content: %{parts: [%{text: if(embedding2?, do: formatted, else: text)}]},
        outputDimensionality: 1536
      }

      body =
        if embedding2?,
          do: body,
          else:
            Map.put(
              body,
              :taskType,
              if(purpose == :query, do: "RETRIEVAL_QUERY", else: "RETRIEVAL_DOCUMENT")
            )

      opts =
        [
          json: body,
          headers: [{"x-goog-api-key", c[:api_key]}],
          retry: false,
          redirect: false,
          receive_timeout: 5_000,
          connect_options: [timeout: 2_000]
        ] ++ (c[:req_options] || [])

      with {:ok, %{status: 200, body: %{"embedding" => %{"values" => vector}}}} <-
             Req.post(
               "#{c[:base_url] || "https://generativelanguage.googleapis.com"}/v1beta/models/#{model}:embedContent",
               opts
             ),
           true <- is_list(vector) and length(vector) == 1536 and Enum.all?(vector, &is_number/1) do
        {:ok, vector, space()}
      else
        _ -> {:error, :embedding_unavailable}
      end
    else
      {:error, :embedding_unavailable}
    end
  end
end

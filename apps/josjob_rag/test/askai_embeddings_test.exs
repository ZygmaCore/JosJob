defmodule JosjobRag.Askai.EmbeddingsTest do
  use ExUnit.Case, async: false
  alias JosjobRag.Askai.Embeddings

  setup do
    original = Application.get_env(:josjob_rag, :askai_embeddings)

    Application.put_env(:josjob_rag, :askai_embeddings,
      model: "gemini-embedding-2",
      api_key: "test",
      req_options: [plug: {Req.Test, Embeddings}]
    )

    on_exit(fn -> Application.put_env(:josjob_rag, :askai_embeddings, original) end)
    :ok
  end

  test "Embedding 2 uses retrieval prefixes and keeps query/document spaces compatible" do
    Req.Test.stub(Embeddings, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      body = Jason.decode!(body)
      refute Map.has_key?(body, "taskType")
      assert body["outputDimensionality"] == 1536
      text = get_in(body, ["content", "parts"]) |> hd() |> Map.fetch!("text")

      assert String.starts_with?(text, "task: question answering | query:") or
               String.starts_with?(text, "title: Guide | text:")

      Req.Test.json(conn, %{embedding: %{values: List.duplicate(0.1, 1536)}})
    end)

    assert {:ok, _, space} = Embeddings.embed("SQL transactions", :query)
    assert {:ok, _, ^space} = Embeddings.embed("SQL transactions", :document, "Guide")
  end

  test "bad dimensions and provider errors never become compatible fallback vectors" do
    Req.Test.stub(Embeddings, &Req.Test.json(&1, %{embedding: %{values: [1, 2]}}))
    assert {:error, :embedding_unavailable} = Embeddings.embed("Question", :query)
  end
end

defmodule JosjobRag.Askai.DocumentTextTest do
  use ExUnit.Case, async: false
  alias JosjobRag.Askai.DocumentText

  setup do
    original = Application.get_env(:josjob_ms, JosjobMs.S3Storage)
    fetch_options = Application.get_env(:josjob_rag, :askai_fetch_options, [])

    Application.put_env(:josjob_ms, JosjobMs.S3Storage,
      public_base_url: "https://materials.example.test/course-files"
    )

    Application.put_env(:josjob_rag, :askai_fetch_options, plug: {Req.Test, DocumentText})
    on_exit(fn -> Application.put_env(:josjob_ms, JosjobMs.S3Storage, original) end)
    on_exit(fn -> Application.put_env(:josjob_rag, :askai_fetch_options, fetch_options) end)
    :ok
  end

  test "accepts only the canonical HTTPS storage prefix without credentials or traversal" do
    assert :ok =
             DocumentText.allowed_url(
               "https://materials.example.test/course-files/transactions.pdf"
             )

    for url <- [
          "http://127.0.0.1/private",
          "https://evil.test/course-files/guide.pdf",
          "https://materials.example.test/other/guide.pdf",
          "https://materials.example.test/course-files/../private",
          "https://materials.example.test/course-files/%2f%2e%2e/private",
          "https://user:password@materials.example.test/course-files/file.pdf",
          "https://materials.example.test/course-files/file.pdf?redirect=internal"
        ] do
      assert {:error, :unsupported_url} = DocumentText.allowed_url(url)
    end
  end

  test "unsupported content never makes an extraction request" do
    assert {:error, :unsupported} =
             DocumentText.extract(%{
               mime_type: "video/mp4",
               url: "https://materials.example.test/course-files/video"
             })
  end

  test "canonical text downloads are extracted as UTF-8 without following redirects" do
    Req.Test.stub(DocumentText, fn conn ->
      Plug.Conn.send_resp(conn, 200, "SQL transaksi menjaga konsistensi.")
    end)

    doc = %{mime_type: "text/plain", url: "https://materials.example.test/course-files/guide.txt"}
    assert {:ok, "SQL transaksi menjaga konsistensi."} = DocumentText.extract(doc)

    Req.Test.stub(DocumentText, fn conn ->
      conn
      |> Plug.Conn.put_resp_header("location", "https://other.test/private")
      |> Plug.Conn.send_resp(302, "")
    end)

    assert {:error, :fetch_failed} = DocumentText.extract(doc)
  end
end

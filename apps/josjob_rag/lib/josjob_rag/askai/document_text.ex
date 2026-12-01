defmodule JosjobRag.Askai.DocumentText do
  @moduledoc "Fetch only canonical storage objects; no arbitrary URL ingestion or redirects."
  @max_bytes 10_000_000

  def extract(doc) do
    with true <- doc.mime_type in ["application/pdf", "text/plain", "text/markdown"],
         :ok <- allowed_url(doc.url),
         {:ok, %{status: 200, body: bytes}} <- fetch(doc.url),
         true <- is_binary(bytes) and byte_size(bytes) <= @max_bytes do
      if doc.mime_type == "application/pdf", do: pdf(bytes), else: text(bytes)
    else
      false -> {:error, :unsupported}
      {:error, _} = error -> error
      _ -> {:error, :fetch_failed}
    end
  end

  def allowed_url(url) do
    base = JosjobMs.Storage.public_url_for("") |> URI.parse()
    uri = URI.parse(url)
    decoded = URI.decode(uri.path || "")

    valid_path? =
      is_binary(uri.path) and String.starts_with?(uri.path, base.path || "/") and
        not String.contains?(decoded, ["\\", "%"]) and
        not Regex.match?(~r/(?:^|\/)\.{1,2}(?:\/|$)/, decoded)

    if uri.scheme == "https" and uri.host == base.host and uri.port == base.port and
         uri.userinfo == nil and uri.query == nil and uri.fragment == nil and
         is_binary(base.host) and valid_path?, do: :ok, else: {:error, :unsupported_url}
  rescue
    _ -> {:error, :unsupported_url}
  end

  defp fetch(url) do
    options = [
      retry: false,
      redirect: false,
      decode_body: false,
      receive_timeout: 15_000,
      connect_options: [timeout: 3_000],
      into: fn {:data, data}, {request, response} ->
        bytes = (response.body || "") <> data

        if byte_size(bytes) <= @max_bytes,
          do: {:cont, {request, %{response | body: bytes}}},
          else: {:halt, {request, %{response | status: 413, body: ""}}}
      end
    ]

    Req.get(url, options ++ Application.get_env(:josjob_rag, :askai_fetch_options, []))
  end

  defp pdf(bytes) do
    path = Path.join(System.tmp_dir!(), "askai-#{Ecto.UUID.generate()}.pdf")

    try do
      File.write!(path, bytes)
      JosjobRag.Extractor.extract(path)
    after
      File.rm(path)
    end
  end

  defp text(bytes) do
    if String.valid?(bytes) and String.trim(bytes) != "",
      do: {:ok, bytes},
      else: {:error, :empty_text}
  end
end

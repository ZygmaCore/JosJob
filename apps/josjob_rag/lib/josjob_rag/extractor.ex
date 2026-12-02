defmodule JosjobRag.Extractor do
  @moduledoc """
  Extracts raw text content from uploaded document files using Xberg.
  """

  require Logger

  @doc """
  Extracts text content from a file path using Xberg.
  Returns {:ok, text} or {:error, reason}.
  """
  def extract(file_path) do
    Logger.debug("Extracting document text")

    case Xberg.extract(input: %Xberg.ExtractInput{kind: :uri, uri: file_path}) do
      {:ok, {:ok, result}} ->
        parse_extraction_result(result)

      {:ok, result} ->
        parse_extraction_result(result)

      {:error, reason} ->
        Logger.warning("Document text extraction failed")
        {:error, reason}

      {:error, type, message} ->
        Logger.warning("Document text extraction failed")
        {:error, {type, message}}

      other ->
        Logger.warning("Document extractor returned an unexpected format")
        {:error, {:unexpected_xberg_format, other}}
    end
  rescue
    e ->
      Logger.warning("Document text extraction failed")
      {:error, e}
  end

  defp parse_extraction_result(%Xberg.ExtractionResult{results: results}) when is_list(results) do
    parse_results_list(results)
  end

  defp parse_extraction_result(%{results: results}) when is_list(results) do
    parse_results_list(results)
  end

  defp parse_extraction_result(%{"results" => results}) when is_list(results),
    do: parse_results_list(results)

  defp parse_extraction_result(_other) do
    Logger.warning("Document extractor returned no recognized text")
    {:error, :no_content_found}
  end

  defp parse_results_list(results) do
    text =
      results
      |> Enum.map(
        &(Map.get(&1, :content) || Map.get(&1, :text) || Map.get(&1, :djot_content) ||
            Map.get(&1, "content") || Map.get(&1, "text") || "")
      )
      |> Enum.filter(&is_binary/1)
      |> Enum.join("\n\n")

    if String.trim(text) == "", do: {:error, :no_content_found}, else: {:ok, text}
  end
end

defmodule JosjobRag.Askai.Chunker do
  @moduledoc "Bounded Unicode passages with overlap and reproducible offsets."
  def split(text, size \\ 2_000, overlap \\ 300) do
    text = text |> String.replace("\r\n", "\n") |> String.trim()
    chunks(text, 0, size, overlap, [])
  end

  defp chunks("", _offset, _size, _overlap, acc), do: Enum.reverse(acc)

  defp chunks(text, offset, size, overlap, acc) do
    prefix = String.slice(text, 0, size)
    boundary = :binary.matches(prefix, "\n\n") |> List.last()

    length =
      case boundary do
        {bytes, _} when bytes > div(size, 2) -> String.length(binary_part(prefix, 0, bytes))
        _ -> String.length(prefix)
      end

    content = String.slice(text, 0, length)
    chunk = %{ordinal: length(acc), content: content, offset: offset}

    if String.length(text) <= length do
      Enum.reverse([chunk | acc])
    else
      step = max(length - overlap, 1)
      chunks(String.slice(text, step..-1//1), offset + step, size, overlap, [chunk | acc])
    end
  end
end

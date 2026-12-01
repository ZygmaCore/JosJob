defmodule JosjobRag.Askai.Evidence do
  @moduledoc "Request-scoped citations generated from authorized domain records."
  def hash(value),
    do: :crypto.hash(:sha256, :erlang.term_to_binary(value)) |> Base.encode16(case: :lower)

  def new(kind, id, title, text, route, revision) do
    %{
      kind: kind,
      source_id: id,
      title: title,
      text: String.slice(text, 0, 3_000),
      route: route,
      revision: hash(revision)
    }
  end

  def bound(items) do
    items
    |> Enum.take(6)
    |> Enum.reduce({[], 12_000}, fn item, {acc, remaining} ->
      text = String.slice(item.text, 0, remaining)

      if text == "",
        do: {acc, remaining},
        else: {acc ++ [%{item | text: text}], remaining - String.length(text)}
    end)
    |> elem(0)
    |> Enum.with_index(1)
    |> Enum.map(fn {item, index} -> Map.put(item, :id, "S#{index}") end)
  end

  def public(item),
    do: item |> Map.drop([:text]) |> Map.put(:excerpt, String.slice(item.text, 0, 450))
end

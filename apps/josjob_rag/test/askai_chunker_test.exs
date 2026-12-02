defmodule JosjobRag.Askai.ChunkerTest do
  use ExUnit.Case, async: true
  alias JosjobRag.Askai.Chunker

  test "passages preserve Unicode and offsets while covering the whole document" do
    text = String.duplicate("Transaksi menjaga konsistensi 数据库.\n\n", 150) |> String.trim()
    chunks = Chunker.split(text)
    assert length(chunks) > 1

    for chunk <- chunks do
      assert String.valid?(chunk.content)
      assert String.length(chunk.content) <= 2000
      assert String.slice(text, chunk.offset, String.length(chunk.content)) == chunk.content
    end

    assert List.last(chunks).offset + String.length(List.last(chunks).content) ==
             String.length(text)

    assert Enum.map(chunks, & &1.ordinal) == Enum.to_list(0..(length(chunks) - 1))
  end

  test "empty extraction has no passages" do
    assert Chunker.split(" \n ") == []
  end
end

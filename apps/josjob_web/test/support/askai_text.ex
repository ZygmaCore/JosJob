defmodule JosjobWeb.TestAskaiText do
  @moduledoc false
  def extract(doc), do: {:ok, doc.description}
end

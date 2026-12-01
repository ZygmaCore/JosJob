defmodule JosjobWeb.TestAskaiAnswerer do
  @moduledoc false
  def generate(_question, evidence) do
    if pid = Application.get_env(:josjob_web, :askai_test_pid),
      do: send(pid, {:evidence, evidence})

    if hook = Application.get_env(:josjob_web, :askai_test_hook), do: hook.()
    ids = Enum.map(evidence, & &1.id)

    {:ok,
     %{
       status: "answered",
       answer: Enum.map_join(ids, " ", &"A sourced fact [#{&1}]."),
       citation_ids: ids,
       provider: "fixture",
       model: "fixture"
     }}
  end
end

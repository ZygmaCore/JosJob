defmodule JosjobWeb.TestAskaiAnswerer do
  @moduledoc false
  def plan_role(question) do
    if pid = Application.get_env(:josjob_web, :askai_test_pid),
      do: send(pid, {:role_plan, question})

    {:ok,
     Application.get_env(:josjob_web, :askai_test_role_plan, %{
       role: "",
       search_terms: [],
       role_families: []
     })}
  end

  def generate(question, evidence) do
    if pid = Application.get_env(:josjob_web, :askai_test_pid) do
      send(pid, {:evidence, evidence})
      send(pid, {:askai_question, question})
    end

    if hook = Application.get_env(:josjob_web, :askai_test_hook), do: hook.()
    ids = Enum.map(evidence, & &1.id)

    answer =
      case Application.get_env(:josjob_web, :askai_test_answer) do
        fun when is_function(fun, 2) ->
          fun.(question, evidence)

        nil when question.knowledge_only and question.allow_general_knowledge ->
          %{
            status: "general_answer",
            answer: "General career guidance from the model.",
            citation_ids: [],
            provider: "fixture",
            model: "fixture"
          }

        nil ->
          %{
            status: "answered",
            answer: Enum.map_join(ids, " ", &"A sourced fact [#{&1}]."),
            citation_ids: ids,
            provider: "fixture",
            model: "fixture"
          }

        answer ->
          answer
      end

    {:ok, answer}
  end
end

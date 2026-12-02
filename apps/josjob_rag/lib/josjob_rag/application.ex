defmodule JosjobRag.Application do
  @moduledoc false
  use Application
  @impl true
  def start(_type, _args) do
    children = [{Task.Supervisor, name: JosjobRag.Askai.Tasks}]

    children =
      if Application.get_env(:josjob_rag, :askai_reconcile, true),
        do: children ++ [JosjobRag.Askai.Reconciler],
        else: children

    Supervisor.start_link(children, strategy: :one_for_one, name: JosjobRag.Supervisor)
  end
end

defmodule JosjobRag.Askai.Reconciler do
  @moduledoc "Recover indexing intent after canonical document mutations or missed jobs."
  use GenServer
  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  @impl true
  def init(_opts) do
    Process.send_after(self(), :reconcile, 5_000)
    {:ok, nil}
  end

  @impl true
  def handle_info(:reconcile, state) do
    if JosjobRag.Askai.Sources.enabled?() do
      %{} |> JosjobRag.Askai.Reconcile.new() |> Oban.insert()
    end

    Process.send_after(self(), :reconcile, 60_000)
    {:noreply, state}
  end
end

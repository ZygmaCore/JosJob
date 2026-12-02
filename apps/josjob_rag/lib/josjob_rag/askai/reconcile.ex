defmodule JosjobRag.Askai.Reconcile do
  @moduledoc "Bounded recovery and backfill of canonical course documents."
  use Oban.Worker,
    queue: :default,
    max_attempts: 3,
    unique: [period: 55, states: [:available, :scheduled, :executing, :retryable]]

  alias JosjobRag.Askai.Sources
  @impl true
  def perform(_) do
    if Sources.enabled?() do
      Sources.query!(
        "DELETE FROM askai_sources s USING documents d WHERE d.id = s.document_id AND (d.course_id IS NULL OR NOT EXISTS (SELECT 1 FROM courses WHERE id = d.course_id))"
      )

      docs =
        Sources.query!(
          """
          SELECT d.id::text FROM documents d LEFT JOIN askai_sources s ON s.document_id = d.id
          WHERE d.course_id IS NOT NULL AND
            (s.id IS NULL OR s.document_updated_at <> d.updated_at OR s.pipeline <> $1
              OR s.status = 'queued')
          ORDER BY d.updated_at, d.id LIMIT 100
          """,
          [Sources.pipeline()]
        )
        |> Enum.map(&JosjobDoc.Documents.get_document(&1["id"]))
        |> Enum.reject(&is_nil/1)

      case Sources.ensure(docs) do
        {:ok, _} -> :ok
        _ -> {:error, :reconcile_failed}
      end
    else
      :ok
    end
  end
end

defmodule Josjob.Repo.Migrations.CreateAskaiRag do
  use Ecto.Migration

  def change do
    create table(:askai_sources, primary_key: false) do
      add :id, :uuid, primary_key: true, default: fragment("gen_random_uuid()")
      add :document_id, references(:documents, type: :uuid, on_delete: :delete_all), null: false
      add :document_revision, :text
      add :document_updated_at, :utc_datetime_usec, null: false
      add :pipeline, :text, null: false
      add :active_version_id, :uuid
      add :status, :text, null: false, default: "queued"
      add :error_code, :text
      add :indexed_at, :utc_datetime_usec
    end

    create unique_index(:askai_sources, [:document_id])

    create table(:askai_source_versions, primary_key: false) do
      add :id, :uuid, primary_key: true, default: fragment("gen_random_uuid()")
      add :source_id, references(:askai_sources, type: :uuid, on_delete: :delete_all), null: false
      add :content_hash, :text, null: false
      add :pipeline, :text, null: false
      add :embedding_space, :text, null: false
    end

    create unique_index(:askai_source_versions, [:source_id, :content_hash, :pipeline])

    create table(:askai_chunks, primary_key: false) do
      add :id, :uuid, primary_key: true, default: fragment("gen_random_uuid()")

      add :version_id, references(:askai_source_versions, type: :uuid, on_delete: :delete_all),
        null: false

      add :ordinal, :integer, null: false
      add :content, :text, null: false
      add :text_offset, :integer, null: false
    end

    execute(
      "ALTER TABLE askai_chunks ADD COLUMN embedding vector(1536)",
      "ALTER TABLE askai_chunks DROP COLUMN embedding"
    )

    create unique_index(:askai_chunks, [:version_id, :ordinal])

    create table(:askai_request_limits, primary_key: false) do
      add :user_id, references(:users, type: :uuid, on_delete: :delete_all), primary_key: true
      add :window_started_at, :utc_datetime_usec, null: false, default: fragment("now()")
      add :request_count, :integer, null: false, default: 0
      add :request_id, :uuid
      add :payload_hash, :text
      add :lease_until, :utc_datetime_usec
    end

    # Invalidating in the database covers every Ash/API/admin mutation path.
    execute(
      """
      CREATE FUNCTION invalidate_askai_document() RETURNS trigger AS $$
      BEGIN
        UPDATE askai_sources SET active_version_id = NULL, document_revision = NULL,
          status = 'queued', error_code = NULL WHERE document_id = NEW.id;
        RETURN NEW;
      END;
      $$ LANGUAGE plpgsql
      """,
      "DROP FUNCTION invalidate_askai_document()"
    )

    execute(
      "CREATE TRIGGER askai_document_updated AFTER UPDATE ON documents FOR EACH ROW EXECUTE FUNCTION invalidate_askai_document()",
      "DROP TRIGGER askai_document_updated ON documents"
    )
  end
end

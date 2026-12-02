defmodule JosjobRag.Askai.Sources do
  @moduledoc "Durable indexing intent, immutable complete passage versions and scoped reads."
  alias Josjob.Repo
  alias JosjobRag.Askai.{Evidence, IndexDocument}

  def enabled?, do: Application.get_env(:josjob_rag, :askai, [])[:enabled] == true

  def revision(doc),
    do:
      Evidence.hash(
        Map.take(doc, [
          :id,
          :title,
          :url,
          :mime_type,
          :course_id,
          :user_id,
          :organization_id,
          :updated_at
        ])
      )

  def pipeline do
    c = JosjobRag.Askai.Embeddings.config()

    if is_binary(c[:api_key]) and c[:api_key] != "",
      do: JosjobRag.Askai.Embeddings.space(),
      else: "lexical:v1"
  end

  def ensure(documents) do
    if enabled?() do
      Repo.transaction(fn ->
        Enum.map(documents, fn doc ->
          [source] =
            query!(
              """
              INSERT INTO askai_sources (document_id, document_revision, document_updated_at, pipeline, status)
              SELECT id, $2, updated_at, $3, 'queued' FROM documents WHERE id::text = $1
              ON CONFLICT (document_id) DO UPDATE SET
                document_revision = EXCLUDED.document_revision,
                document_updated_at = EXCLUDED.document_updated_at,
                pipeline = EXCLUDED.pipeline,
                active_version_id = CASE WHEN askai_sources.document_revision = EXCLUDED.document_revision
                  AND askai_sources.pipeline = EXCLUDED.pipeline THEN askai_sources.active_version_id ELSE NULL END,
                status = CASE WHEN askai_sources.document_revision = EXCLUDED.document_revision
                  AND askai_sources.pipeline = EXCLUDED.pipeline THEN askai_sources.status ELSE 'queued' END
              RETURNING id::text, status
              """,
              [doc.id, revision(doc), pipeline()]
            )

          if source["status"] in ["queued", "failed"] do
            case %{"document_id" => doc.id} |> IndexDocument.new() |> Oban.insert() do
              {:ok, _} -> :ok
              {:error, reason} -> Repo.rollback(reason)
            end
          end

          source
        end)
      end)
    else
      {:error, :disabled}
    end
  end

  def status(document_id, status, error \\ nil) do
    query!(
      "UPDATE askai_sources SET status = $2, error_code = $3 WHERE document_id::text = $1 AND active_version_id IS NULL",
      [document_id, status, error]
    )

    :ok
  end

  def ready?(doc) do
    query!(
      "SELECT id FROM askai_sources WHERE document_id::text = $1 AND document_revision = $2 AND pipeline = $3 AND status = 'ready'",
      [doc.id, revision(doc), pipeline()]
    ) != []
  end

  def requeue(doc) do
    query!(
      "UPDATE askai_sources SET active_version_id = NULL, status = 'queued', error_code = NULL WHERE document_id::text = $1",
      [doc.id]
    )

    %{"document_id" => doc.id} |> IndexDocument.new() |> Oban.insert()
  end

  def store(doc, chunks, vectors, space) do
    Repo.transaction(fn ->
      # Lock the canonical document first, matching the document-update trigger's order.
      [current] =
        query!("SELECT updated_at FROM documents WHERE id::text = $1 FOR UPDATE", [doc.id])

      [source] =
        query!(
          "SELECT id::text, document_revision, document_updated_at, pipeline FROM askai_sources WHERE document_id::text = $1 FOR UPDATE",
          [doc.id]
        )

      if source["document_revision"] != revision(doc) or
           source["document_updated_at"] != current["updated_at"] or
           source["pipeline"] != pipeline() do
        Repo.rollback(:stale_source)
      end

      content_hash = Evidence.hash(Enum.map(chunks, & &1.content))

      [version] =
        query!(
          """
          INSERT INTO askai_source_versions (source_id, content_hash, pipeline, embedding_space)
          VALUES ($1::text::uuid, $2, $3, $4)
          ON CONFLICT (source_id, content_hash, pipeline) DO UPDATE SET embedding_space = EXCLUDED.embedding_space
          RETURNING id::text
          """,
          [source["id"], content_hash, pipeline(), space]
        )

      query!("DELETE FROM askai_chunks WHERE version_id::text = $1", [version["id"]])

      Enum.zip(chunks, vectors)
      |> Enum.each(fn {chunk, vector} ->
        query!(
          """
          INSERT INTO askai_chunks (version_id, ordinal, content, text_offset, embedding)
          VALUES ($1::text::uuid, $2, $3, $4, $5::text::vector)
          """,
          [
            version["id"],
            chunk.ordinal,
            chunk.content,
            chunk.offset,
            if(vector, do: JosjobRag.VectorStore.format_vector(vector), else: nil)
          ]
        )
      end)

      query!(
        "UPDATE askai_sources SET active_version_id = $2::text::uuid, status = 'ready', error_code = NULL, indexed_at = now() WHERE id::text = $1",
        [source["id"], version["id"]]
      )

      query!("DELETE FROM askai_source_versions WHERE source_id::text = $1 AND id::text <> $2", [
        source["id"],
        version["id"]
      ])

      version["id"]
    end)
  end

  def passages(documents, question, vector, space) do
    ids = Enum.map(documents, & &1.id)
    # IDs come exclusively from Materials.context/3. Filter canonical identity,
    # current revision and active version in SQL before scoring or limiting.
    query!(
      """
      WITH allowed AS MATERIALIZED (
        SELECT c.id::text AS chunk_id, c.content, c.ordinal, c.embedding,
          d.id::text AS document_id, d.title, s.document_revision,
          v.id::text AS version_id, v.embedding_space
        FROM askai_sources s
        JOIN documents d ON d.id = s.document_id AND d.updated_at = s.document_updated_at
        JOIN askai_source_versions v ON v.id = s.active_version_id AND v.source_id = s.id
        JOIN askai_chunks c ON c.version_id = v.id
        WHERE d.id::text = ANY($1::text[]) AND s.status = 'ready'
      ), scored AS (
        SELECT *, ts_rank_cd(to_tsvector('simple', content), websearch_to_tsquery('simple', $2)) AS lexical,
          CASE WHEN embedding_space = $4 AND embedding IS NOT NULL AND $3::text IS NOT NULL
            THEN 1 - (embedding <=> $3::text::vector) ELSE NULL END AS semantic
        FROM allowed
      )
      SELECT chunk_id, content, ordinal, document_id, title, document_revision, version_id,
        lexical, semantic FROM scored
      WHERE lexical > 0 OR semantic >= 0.55
      ORDER BY (CASE WHEN lexical > 0 THEN 1 ELSE 0 END) DESC, semantic DESC NULLS LAST, lexical DESC, chunk_id
      LIMIT 24
      """,
      [
        ids,
        Enum.join(JosjobRag.Askai.CareerContext.terms(question), " OR "),
        if(vector, do: JosjobRag.VectorStore.format_vector(vector), else: nil),
        space
      ]
    )
  end

  def query!(sql, params \\ []) do
    %{columns: columns, rows: rows} =
      Ecto.Adapters.SQL.query!(Repo, sql, params, timeout: 5_000, log: false)

    Enum.map(rows || [], &Map.new(Enum.zip(columns || [], &1)))
  end
end

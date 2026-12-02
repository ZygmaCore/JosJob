defmodule JosjobRag.Askai.CareerSearch do
  @moduledoc "Bounded question-based retrieval over public active job facts."
  require Ash.Query
  alias JosjobRag.Askai.Sources

  def jobs(question, filters, opts \\ []) do
    tokens = terms(question)

    if tokens == [] do
      {:ok, []}
    else
      ids =
        Sources.query!(
          """
          WITH candidates AS (
            SELECT id, posted_at, created_at,
              setweight(to_tsvector('simple', coalesce(title, '')), 'A') ||
              setweight(to_tsvector('simple', coalesce(requirements::text, '')), 'A') ||
              setweight(to_tsvector('simple', coalesce(description, '')), 'B') AS terms
            FROM jobs
            WHERE status = 'active'
              AND ($2 = '' OR position(lower($2) in lower(coalesce(location, ''))) > 0)
              AND ($3 = '' OR position(lower($3) in lower(coalesce(industry, ''))) > 0)
              AND ($4 = '' OR employment_type = $4)
              AND ($5 = '' OR work_mode = $5)
          )
          SELECT id::text FROM candidates
          WHERE terms @@ websearch_to_tsquery('simple', $1)
          ORDER BY ts_rank_cd(terms, websearch_to_tsquery('simple', $1)) DESC,
            posted_at DESC NULLS LAST, created_at DESC, id
          LIMIT 40
          """,
          [Enum.join(tokens, if(opts[:match] == :any, do: " OR ", else: " "))] ++
            Enum.map(~w(location industry employment_type work_mode), &(filters[&1] || ""))
        )
        |> Enum.map(& &1["id"])

      with {:ok, jobs} <-
             JosjobJob.Job
             |> Ash.Query.filter(id in ^ids and status == "active")
             |> Ash.Query.load(:organization)
             |> Ash.read(authorize?: false) do
        positions = ids |> Enum.with_index() |> Map.new()
        {:ok, Enum.sort_by(jobs, &Map.fetch!(positions, &1.id))}
      end
    end
  end

  def terms(question) do
    stop =
      ~w(the and what how does this that with from for are can about please explain
      saya yang dan apa bagaimana untuk dengan dari ini itu jelaskan
      skill skills required requirements need needs job jobs role roles career careers
      looking next build become should which want would could me my am do is a an
      learn develop improve tell help some these those i you your as in to of on
      cite sources source briefly brief show give list
      keahlian keterampilan pekerjaan posisi karier ingin butuh dibutuhkan harus bisa menjadi)

    tokens =
      Regex.scan(~r/[\p{L}\p{N}+#.]+/u, String.downcase(question))
      |> List.flatten()
      |> Enum.map(&String.trim_trailing(&1, "."))
      |> Enum.reject(&(&1 in stop))
      |> Enum.uniq()
      |> Enum.take(20)

    specific =
      Enum.reject(tokens, &(&1 in ~w(developer developers engineer engineers junior senior)))

    if specific == [], do: tokens, else: specific
  end
end

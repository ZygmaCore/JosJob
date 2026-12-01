defmodule JosjobRag.Askai.RequestLimit do
  @moduledoc "Database-backed per-user rate limits and leases shared across release nodes."
  alias JosjobRag.Askai.{Evidence, Sources}
  alias Josjob.Repo

  def acquire(user, request_id, payload) do
    Repo.transaction(fn ->
      Sources.query!(
        "INSERT INTO askai_request_limits (user_id) VALUES ($1::text::uuid) ON CONFLICT DO NOTHING",
        [user.id]
      )

      [row] =
        Sources.query!(
          """
          SELECT request_id::text, payload_hash, lease_until > now() AS busy,
            window_started_at > now() - interval '1 minute' AS same_window, request_count
          FROM askai_request_limits WHERE user_id::text = $1 FOR UPDATE
          """,
          [user.id]
        )

      hash = Evidence.hash(payload)

      cond do
        row["request_id"] == request_id and row["payload_hash"] != hash ->
          Repo.rollback(:idempotency_conflict)

        row["busy"] == true ->
          Repo.rollback(:request_in_progress)

        row["same_window"] and row["request_count"] >= 10 ->
          Repo.rollback(:rate_limited)

        true ->
          Sources.query!(
            """
            UPDATE askai_request_limits SET request_id = $2::text::uuid, payload_hash = $3,
              request_count = CASE WHEN $4 THEN request_count + 1 ELSE 1 END,
              window_started_at = CASE WHEN $4 THEN window_started_at ELSE now() END,
              lease_until = now() + interval '35 seconds' WHERE user_id::text = $1
            """,
            [user.id, request_id, hash, row["same_window"]]
          )

          :ok
      end
    end)
  end

  def release(user, request_id) do
    Sources.query!(
      "UPDATE askai_request_limits SET lease_until = NULL WHERE user_id::text = $1 AND request_id::text = $2",
      [user.id, request_id]
    )

    :ok
  end
end

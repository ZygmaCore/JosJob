defmodule Josjob.Payments.Midtrans.Client do
  @moduledoc """
  Klien tipis Midtrans Snap API di atas `Req` — cermin `Josjob.Payments.Stripe.Client`.

  Kredensial dibaca dari config `:josjob, Josjob.Payments.Midtrans` (di-set dari
  envs/.env di runtime.exs):

      config :josjob, Josjob.Payments.Midtrans,
        server_key: "SB-Mid-server-...",
        client_key: "SB-Mid-client-...",
        is_production: false,
        api_base: nil

  Auth: HTTP Basic dengan Server Key (`base64(server_key <> ":")`). Snap token
  dibuat via `POST /snap/v1/transactions` (201); status transaksi dibaca via
  `GET /v2/:order_id/status` (200). Semua fungsi mengembalikan
  `{:ok, body_map}` untuk status 2xx, atau `{:error, reason}`.

  `order_id` dibuat oleh `build_order_id/2`: `josjob-<8hex class>-<8hex user>-<8hex acak>`
  (33 karakter, ≤ 50 batas Midtrans, karakter `[A-Za-z0-9-]`, unik tiap pemanggilan
  berkat segmen acak). Pemetaan order_id -> (class, user) yang otoritatif ada di
  baris `Payment` lokal (metadata), bukan di order_id — order_id hanya pembawa.
  """
  require Logger

  @sandbox_base "https://app.sandbox.midtrans.com"
  @production_base "https://app.midtrans.com"

  @type result :: {:ok, map()} | {:error, term()}

  @doc """
  Buat transaksi Snap. `params` = body JSON Midtrans (`transaction_details`,
  `item_details`, `customer_details`, `credit_card`). Sukses (201) ->
  `%{"token" => snap_token, "redirect_url" => url}`.
  """
  @spec create_snap_transaction(map()) :: result()
  def create_snap_transaction(params) when is_map(params) do
    request(:post, "/snap/v1/transactions", params)
  end

  @doc "Ambil status transaksi dari Midtrans (sumber kebenaran untuk confirm)."
  @spec get_transaction_status(String.t()) :: result()
  def get_transaction_status(order_id) when is_binary(order_id) do
    request(:get, "/v2/#{URI.encode(order_id)}/status", nil)
  end

  @doc "Bangun order_id Midtrans yang unik & ≤ 50 karakter."
  @spec build_order_id(String.t() | nil, String.t() | nil) :: String.t()
  def build_order_id(class_id, user_id) do
    "josjob-#{short_id(class_id)}-#{short_id(user_id)}-#{random_hex(4)}"
  end

  # 8 karakter heks pertama UUID (tanpa dash); nil -> segmen acak (tetap unik).
  defp short_id(nil), do: random_hex(4)

  defp short_id(id) when is_binary(id) do
    id |> String.replace("-", "") |> String.slice(0, 8)
  end

  defp random_hex(bytes), do: :crypto.strong_rand_bytes(bytes) |> Base.encode16(case: :lower)

  @doc "Client Key (aman untuk browser — hanya merender snap.js)."
  def client_key, do: cfg()[:client_key]

  @doc "Server Key (hanya server — JANGAN pernah dikirim ke klien)."
  def server_key, do: cfg()[:server_key]

  @doc "Apakah memakai endpoint produksi (bukan sandbox)."
  def production?, do: cfg()[:is_production] == true

  @doc "Base URL API Midtrans (override via MIDTRANS_API_BASE bila di-set)."
  def base_url do
    cfg()[:api_base] || if production?(), do: @production_base, else: @sandbox_base
  end

  defp request(method, path, params) do
    case cfg()[:server_key] do
      key when is_binary(key) and key != "" ->
        do_request(method, path, params, key)

      _ ->
        {:error, :missing_midtrans_server_key}
    end
  end

  defp do_request(method, path, params, key) do
    # POST membuat transaksi: tanpa idempotency key -> jangan retry otomatis.
    # GET status aman di-retry (read-only).
    retry_opt = if method == :get, do: :safe, else: false

    req =
      Req.new(
        base_url: base_url(),
        auth: {:basic, "#{key}:"},
        headers: [{"accept", "application/json"}],
        receive_timeout: 30_000,
        retry: retry_opt
      )

    options = [method: method, url: path] ++ request_body(params)

    case Req.request(req, options) do
      {:ok, %{status: status, body: body}} when status in 200..299 ->
        {:ok, body}

      {:ok, %{status: status, body: body}} ->
        {:error, {:midtrans_error, status, body}}

      {:error, reason} ->
        {:error, {:http_error, reason}}
    end
  end

  defp request_body(params) when is_map(params) and map_size(params) > 0 do
    [json: params]
  end

  defp request_body(_params), do: []

  defp cfg, do: Application.get_env(:josjob, Josjob.Payments.Midtrans, [])
end

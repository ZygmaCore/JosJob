defmodule JosjobWeb.Api.MidtransNotificationController do
  @moduledoc """
  Endpoint notifikasi Midtrans (HTTPS notification webhook). TANPA auth user —
  keaslian diverifikasi via `signature_key` (SHA512 dari order_id + status_code
  + gross_amount + Server Key) di `Josjob.Payments.Billing`.

  Payload Midtrans berupa JSON yang sudah di-parse oleh Plug (tanda tangan
  berbasis field, bukan raw body — `CacheBodyReader` TIDAK perlu diperluas).

  Selalu balas cepat: 200 bila diterima/diproses (termasuk duplikat), 400 bila
  signature/verifikasi gagal (Midtrans akan mencoba ulang untuk 4xx/5xx).
  Notifikasi bisa datang berulang / tak berurutan — idempotensi ditangani
  `Josjob.Payments.WebhookHandler.process_midtrans/1`.
  """
  use JosjobWeb, :controller

  require Logger

  alias Josjob.Payments.Billing

  def handle(conn, _params) do
    payload = conn.body_params

    case Billing.handle_midtrans_notification(payload) do
      {:ok, %{notification: _notification, payment: payment}} ->
        # Backstop fulfilment: bila pembayaran sukses, pastikan enrolment ada
        # meski klien tidak pernah memanggil /confirm (async safety).
        maybe_fulfill_enrollment(payment)
        send_resp(conn, 200, "")

      {:error, reason} ->
        Logger.warning("Notifikasi Midtrans ditolak: #{inspect(reason)}")
        send_resp(conn, 400, "")
    end
  end

  # Cross-domain fulfilment lives in the web layer (JosjobWeb.Enrollments), not
  # the payments domain. Best-effort: never fail the 200 ack on a fulfilment hiccup.
  # Hanya fulfil bila notifikasi ini sukses DAN baris Payment lokal membawa
  # metadata class_id + user_id (dibuat saat intent).
  defp maybe_fulfill_enrollment(%{metadata: %{"class_id" => cid, "user_id" => uid}} = payment)
       when is_binary(cid) and is_binary(uid) do
    if payment.status in ["settlement", "capture"] do
      JosjobWeb.Enrollments.fulfill(cid, uid)
    else
      :ok
    end
  rescue
    e -> Logger.warning("Webhook enrolment fulfilment failed: #{inspect(e)}")
  end

  defp maybe_fulfill_enrollment(_payment), do: :ok
end

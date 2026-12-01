defmodule Josjob.Payments.Midtrans.Notification do
  @moduledoc """
  Verifikasi & pemetaan notifikasi Midtrans (HTTPS notification webhook).

  Skema Midtrans: `signature_key = SHA512(order_id <> status_code <>
  gross_amount <> server_key)` (konkatenasi polos, heksadesimal huruf kecil).
  `verify_signature/2` menghitung ulang dari field payload dan membandingkan
  konstan-waktu (cermin `Josjob.Payments.Stripe.Webhook.secure_compare/2`).

  Sebuah transaksi dihitung BERHASIL hanya bila `status_code == "200"` DAN
  `transaction_status` adalah `"settlement"`/`"capture"` DAN `fraud_status`
  tidak menolak: untuk kartu, `fraud_status` harus `"accept"` (`"challenge"`
  butuh review manual, `"deny"` = ditolak); untuk kanal non-kartu (VA, QRIS,
  dsb.) Midtrans tidak mengirim `fraud_status` sama sekali, jadi ketiadaan
  field itu dianggap lolos.

  `event_id/1` = `transaction_id:transaction_status` — kunci dedup notifikasi:
  tiap perubahan status adalah event berbeda, pengiriman ulang status yang sama
  adalah duplikat. `transaction_id` saja TIDAK cukup (status pending ->
  settlement memakai transaction_id yang sama).
  """
  import Bitwise

  @doc """
  Verifikasi `signature_key` pada payload notifikasi (map hasil decode JSON).
  Mengembalikan `:ok` atau `{:error, reason}` (`:missing_input`,
  `:invalid_payload`, atau `:signature_mismatch`).
  """
  @spec verify_signature(map(), binary()) :: :ok | {:error, atom()}
  def verify_signature(payload, server_key)
      when is_map(payload) and is_binary(server_key) and server_key != "" do
    with {:ok, order_id, status_code, gross_amount, signature} <- signature_fields(payload),
         :ok <- verify(order_id, status_code, gross_amount, signature, server_key) do
      :ok
    end
  end

  def verify_signature(_payload, _server_key), do: {:error, :missing_input}

  @doc """
  Apakah payload ini menandakan pembayaran berhasil (boleh fulfil enrolment).
  """
  @spec successful?(map()) :: boolean()
  def successful?(payload) when is_map(payload) do
    status = payload["transaction_status"]
    status_code = payload["status_code"] |> to_string()
    fraud = payload["fraud_status"]

    status_code == "200" and status in ["settlement", "capture"] and
      (is_nil(fraud) or fraud == "accept")
  end

  def successful?(_payload), do: false

  @doc """
  Status transaksi Midtrans apa adanya (untuk disimpan verbatim di `Payment.status`,
  cermin Stripe yang menyimpan status verbatim).
  """
  @spec transaction_status(map()) :: String.t() | nil
  def transaction_status(payload) when is_map(payload), do: payload["transaction_status"]
  def transaction_status(_payload), do: nil

  @doc "Order id merchant pada payload."
  @spec order_id(map()) :: String.t() | nil
  def order_id(payload) when is_map(payload), do: payload["order_id"]
  def order_id(_payload), do: nil

  @doc "Gross amount (integer rupiah) pada payload, atau nil bila bukan angka."
  @spec gross_amount(map()) :: integer() | nil
  def gross_amount(%{"gross_amount" => amount}) when is_integer(amount), do: amount

  def gross_amount(%{"gross_amount" => amount}) when is_binary(amount) do
    case Integer.parse(amount) do
      {n, _} -> n
      :error -> nil
    end
  end

  def gross_amount(_payload), do: nil

  @doc "Kunci dedup event: `transaction_id:transaction_status`."
  @spec event_id(map()) :: String.t() | nil
  def event_id(%{"transaction_id" => tid, "transaction_status" => status})
      when is_binary(tid) and is_binary(status) do
    tid <> ":" <> status
  end

  def event_id(_payload), do: nil

  defp signature_fields(%{
         "order_id" => order_id,
         "status_code" => status_code,
         "gross_amount" => gross_amount,
         "signature_key" => signature
       })
       when is_binary(order_id) and not is_nil(status_code) and
              not is_nil(gross_amount) and is_binary(signature) do
    {:ok, order_id, to_string(status_code), to_string(gross_amount), signature}
  end

  defp signature_fields(_payload), do: {:error, :invalid_payload}

  defp verify(order_id, status_code, gross_amount, signature, server_key) do
    expected =
      :sha512
      |> :crypto.hash(order_id <> status_code <> gross_amount <> server_key)
      |> Base.encode16(case: :lower)

    if secure_compare(signature, expected), do: :ok, else: {:error, :signature_mismatch}
  end

  # Perbandingan konstan-waktu tanpa perlu dep Plug pada app :josjob
  # (duplikat kecil dari `Josjob.Payments.Stripe.Webhook` — sengaja, agar modul
  # Midtrans tidak bergantung pada modul Stripe).
  defp secure_compare(left, right)
       when is_binary(left) and is_binary(right) and byte_size(left) == byte_size(right) do
    left
    |> :binary.bin_to_list()
    |> Enum.zip(:binary.bin_to_list(right))
    |> Enum.reduce(0, fn {a, b}, acc -> bor(acc, bxor(a, b)) end)
    |> Kernel.==(0)
  end

  defp secure_compare(_left, _right), do: false
end

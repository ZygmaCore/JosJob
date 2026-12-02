defmodule Josjob.Payments.WebhookHandler do
  @moduledoc """
  Memproses event webhook secara idempoten — Stripe maupun Midtrans.

  Tiap event dicatat di `WebhookEvent` (kunci unik `gateway` +
  `gateway_event_id`). Event yang sudah `:processed` dilewati
  (`{:ok, :duplicate, ...}`). Sisanya diarahkan ke `Sync` sesuai gateway.
  Event tak dikenal tetap dicatat dan dianggap sukses.

  Stripe: `process/1` memakai `id`/`type` event. Midtrans: `process_midtrans/1`
  memakai `transaction_id:transaction_status` sebagai id event (lihat
  `Josjob.Payments.Midtrans.Notification.event_id/1`).
  """
  alias Josjob.Payments
  alias Josjob.Payments.Midtrans.Notification
  alias Josjob.Payments.Sync

  require Logger

  @spec process(map()) :: {:ok, atom()} | {:error, term()}
  def process(%{"id" => event_id, "type" => type} = event) do
    case Payments.get_webhook_event(:stripe, event_id, authorize?: false) do
      {:ok, %{status: :processed}} ->
        {:ok, :duplicate}

      {:ok, %{} = record} ->
        dispatch(record, type, event)

      _ ->
        case Payments.record_webhook_event(
               %{
                 gateway: :stripe,
                 gateway_event_id: event_id,
                 stripe_event_id: event_id,
                 type: type,
                 payload: event
               },
               authorize?: false
             ) do
          {:ok, record} -> dispatch(record, type, event)
          {:error, reason} -> {:error, reason}
        end
    end
  end

  def process(_event), do: {:error, :invalid_event}

  @doc """
  Proses satu notifikasi Midtrans (map hasil decode JSON, signature SUDAH
  diverifikasi oleh pemanggil). Mengembalikan `{:ok, :processed | :duplicate,
  payment}` — `payment` adalah baris `Payment` lokal hasil sinkronisasi (atau
  nil bila order_id tidak dikenal dan sinkronisasi gagal dicatat). Notifikasi
  untuk order yang tak dikenal tetap dicatat + disinkronkan (tanpa metadata),
  tapi tidak pernah memicu fulfilment (fulfilment butuh metadata class/user
  dari baris Payment yang dibuat saat intent).
  """
  @spec process_midtrans(map()) ::
          {:ok, :processed | :duplicate, Payments.Payment.t() | nil} | {:error, term()}
  def process_midtrans(payload) when is_map(payload) do
    case Notification.event_id(payload) do
      nil ->
        {:error, :invalid_event}

      event_id ->
        case Payments.get_webhook_event(:midtrans, event_id, authorize?: false) do
          {:ok, %{status: :processed}} ->
            {:ok, :duplicate, payment_for_order(Notification.order_id(payload))}

          {:ok, %{} = record} ->
            dispatch_midtrans(record, payload)

          _ ->
            case Payments.record_webhook_event(
                   %{
                     gateway: :midtrans,
                     gateway_event_id: event_id,
                     type: "midtrans." <> (Notification.transaction_status(payload) || "unknown"),
                     payload: payload
                   },
                   authorize?: false
                 ) do
              {:ok, record} -> dispatch_midtrans(record, payload)
              {:error, reason} -> {:error, reason}
            end
        end
    end
  end

  def process_midtrans(_payload), do: {:error, :invalid_event}

  defp dispatch_midtrans(record, payload) do
    case Sync.sync_midtrans_payment(payload) do
      {:ok, payment} ->
        mark(record, :mark_processed)
        {:ok, :processed, payment}

      {:error, reason} ->
        mark(record, :mark_failed)
        Logger.warning("Gagal memproses notifikasi Midtrans: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp payment_for_order(nil), do: nil

  defp payment_for_order(order_id) do
    case Payments.get_payment_by_order_id(order_id, authorize?: false) do
      {:ok, payment} -> payment
      _ -> nil
    end
  end

  defp dispatch(record, type, event) do
    object = get_in(event, ["data", "object"]) || %{}

    case handle(type, object) do
      {:ok, _result} ->
        mark(record, :mark_processed)
        {:ok, :processed}

      :ok ->
        mark(record, :mark_processed)
        {:ok, :processed}

      {:error, reason} ->
        mark(record, :mark_failed)
        Logger.warning("Gagal memproses webhook Stripe #{type}: #{inspect(reason)}")
        {:error, reason}
    end
  end

  # Pembayaran sekali bayar.
  defp handle("payment_intent." <> _rest, object), do: Sync.sync_payment(object)
  # Langganan.
  defp handle("customer.subscription." <> _rest, object), do: Sync.sync_subscription(object)
  # Katalog produk/harga.
  defp handle("product." <> _rest, object), do: Sync.sync_product(object)
  defp handle("price." <> _rest, object), do: Sync.sync_price(object)
  # Event lain: cukup dicatat.
  defp handle(_type, _object), do: :ok

  defp mark(record, action) do
    record
    |> Ash.Changeset.for_update(action)
    |> Ash.update(authorize?: false)
  end
end

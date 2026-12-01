defmodule Josjob.Payments do
  @moduledoc """
  Domain pembayaran (Stripe + Midtrans). Menyimpan mirror objek gateway —
  Customer, Product, Price, Payment, Subscription — plus log idempotensi
  webhook (`WebhookEvent`, satu tabel untuk kedua gateway).

  Titik masuk publik dari sisi aplikasi adalah `Josjob.Payments.Billing`.
  Resource di sini TIDAK memakai policy Ash; akses dikontrol di lapisan web
  (plug `ApiAuth` untuk klien, `RequireAdmin` untuk CMS). Operasi sistem
  (Billing/WebhookHandler) memanggil action dengan `authorize?: false`.
  """
  use Ash.Domain

  resources do
    resource Josjob.Payments.Customer do
      define(:create_customer, action: :create)
      define(:upsert_customer, action: :upsert)
      define(:get_customer, action: :read, get_by: [:id])
      define(:get_customer_by_user, action: :read, get_by: [:user_id])
      define(:get_customer_by_stripe_id, action: :read, get_by: [:stripe_customer_id])
    end

    resource Josjob.Payments.Product do
      define(:upsert_product, action: :upsert)
    end

    resource Josjob.Payments.Price do
      define(:upsert_price, action: :upsert)
    end

    resource Josjob.Payments.Payment do
      define(:upsert_payment, action: :upsert)
      define(:upsert_midtrans_payment, action: :upsert_midtrans)
      define(:get_payment_by_stripe_id, action: :read, get_by: [:stripe_payment_intent_id])
      define(:get_payment_by_order_id, action: :read, get_by: [:order_id])
    end

    resource Josjob.Payments.Subscription do
      define(:upsert_subscription, action: :upsert)
      define(:get_subscription_by_stripe_id, action: :read, get_by: [:stripe_subscription_id])
    end

    resource Josjob.Payments.WebhookEvent do
      define(:record_webhook_event, action: :create)
      define(:get_webhook_event_by_stripe_id, action: :read, get_by: [:stripe_event_id])

      define(:get_webhook_event,
        action: :read,
        get_by: [:gateway, :gateway_event_id]
      )
    end
  end
end

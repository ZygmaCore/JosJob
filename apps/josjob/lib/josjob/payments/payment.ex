defmodule Josjob.Payments.Payment do
  @moduledoc """
  Catatan satu pembayaran sekali bayar. `gateway` membedakan asal: `:stripe`
  (PaymentIntent) atau `:midtrans` (transaksi Snap). `status` menyimpan status
  gateway verbatim (string) supaya tahan terhadap status baru. `amount` dalam
  satuan terkecil mata uang (sen untuk USD, rupiah untuk IDR).
  """
  use Ash.Resource,
    otp_app: :josjob,
    data_layer: AshPostgres.DataLayer,
    domain: Josjob.Payments

  postgres do
    table("payments")
    repo(Josjob.Repo)
  end

  attributes do
    uuid_primary_key(:id)

    # Gateway asal pembayaran (default :stripe = perilaku lama).
    attribute(:gateway, :atom,
      constraints: [one_of: [:stripe, :midtrans]],
      default: :stripe,
      public?: true
    )

    # Stripe: id PaymentIntent (wajib). Midtrans: nil — kuncinya `order_id`.
    attribute(:stripe_payment_intent_id, :string, public?: true)
    # Midtrans: order_id merchant (unik per gateway). Stripe: nil.
    attribute(:order_id, :string, public?: true)

    attribute(:amount, :integer, public?: true)
    attribute(:currency, :string, default: "usd", public?: true)
    attribute(:status, :string, public?: true)
    attribute(:description, :string, public?: true)
    attribute(:metadata, :map, default: %{}, public?: true)

    create_timestamp(:inserted_at)
    update_timestamp(:updated_at)
  end

  identities do
    identity(:unique_stripe_payment_intent_id, [:stripe_payment_intent_id])
    # Baris Stripe punya order_id nil; Postgres menganggap NULL berbeda-beda
    # di unique index, jadi identitas ini hanya mengikat baris Midtrans.
    identity(:unique_midtrans_order_id, [:gateway, :order_id])
  end

  relationships do
    belongs_to :customer, Josjob.Payments.Customer do
      public?(true)
      attribute_writable?(true)
    end
  end

  actions do
    default_accept([
      :gateway,
      :stripe_payment_intent_id,
      :order_id,
      :amount,
      :currency,
      :status,
      :description,
      :metadata,
      :customer_id
    ])

    defaults([:create, :read, :update, :destroy])

    create :upsert do
      upsert?(true)
      upsert_identity(:unique_stripe_payment_intent_id)

      accept([
        :stripe_payment_intent_id,
        :amount,
        :currency,
        :status,
        :description,
        :metadata,
        :customer_id
      ])
    end

    create :upsert_midtrans do
      upsert?(true)
      upsert_identity(:unique_midtrans_order_id)

      accept([
        :gateway,
        :order_id,
        :amount,
        :currency,
        :status,
        :description,
        :metadata,
        :customer_id
      ])
    end
  end
end

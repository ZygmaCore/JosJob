defmodule Josjob.Repo.Migrations.AddMidtransPaymentSupport do
  @moduledoc """
  Dukungan Midtrans Snap di samping Stripe.

  - `payments`: kolom `gateway` (default "stripe") + `order_id` (Midtrans),
    `stripe_payment_intent_id` boleh NULL (baris Midtrans tidak punya PI id),
    unique index (`gateway`, `order_id`).
  - `payment_webhook_events`: kolom `gateway` + `gateway_event_id` (kunci
    dedup lintas gateway) + unique index. Baris Stripe lama di-backfill
    (`gateway_event_id = stripe_event_id`) sebelum kolom dikunci NOT NULL;
    `stripe_event_id` boleh NULL (baris Midtrans tidak punya evt id).
  - `courses`: kolom `price_cents_idr` (harga rupiah untuk Midtrans).

  Ditulis tangan — `mix ash_postgres.generate_migrations` juga mengusulkan
  pembuatan ulang tabel coaching/sertifikat/CV (snapshot mereka belum pernah
  dibuat) dan `skill_tags` (sudah ada sejak 20261126135335); semua itu
  sengaja TIDAK dimasukkan ke sini karena tabel/kolom tersebut sudah ada di DB.
  """

  use Ecto.Migration

  def up do
    alter table(:payments) do
      add :gateway, :text, default: "stripe"
      add :order_id, :text
      modify :stripe_payment_intent_id, :text, null: true
    end

    create unique_index(:payments, [:gateway, :order_id],
             name: "payments_unique_midtrans_order_id_index"
           )

    alter table(:payment_webhook_events) do
      add :gateway, :text, default: "stripe"
      add :gateway_event_id, :text
    end

    execute(
      "UPDATE payment_webhook_events SET gateway_event_id = stripe_event_id WHERE gateway_event_id IS NULL"
    )

    alter table(:payment_webhook_events) do
      modify :gateway_event_id, :text, null: false
      modify :stripe_event_id, :text, null: true
    end

    create unique_index(:payment_webhook_events, [:gateway, :gateway_event_id],
             name: "payment_webhook_events_unique_gateway_event_id_index"
           )

    alter table(:courses) do
      add :price_cents_idr, :bigint
    end
  end

  def down do
    alter table(:courses) do
      remove :price_cents_idr
    end

    drop_if_exists unique_index(:payment_webhook_events, [:gateway, :gateway_event_id],
                     name: "payment_webhook_events_unique_gateway_event_id_index"
                   )

    # Gagal bila masih ada baris Midtrans (stripe_event_id NULL) — hapus dulu
    # baris gateway=midtrans sebelum rollback bila itu yang diinginkan.
    alter table(:payment_webhook_events) do
      modify :stripe_event_id, :text, null: false
      modify :gateway_event_id, :text, null: true
      remove :gateway_event_id
      remove :gateway
    end

    drop_if_exists unique_index(:payments, [:gateway, :order_id],
                     name: "payments_unique_midtrans_order_id_index"
                   )

    alter table(:payments) do
      modify :stripe_payment_intent_id, :text, null: false
      remove :order_id
      remove :gateway
    end
  end
end

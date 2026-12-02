defmodule Josjob.Payments.Midtrans.NotificationTest do
  use ExUnit.Case, async: true

  alias Josjob.Payments.Midtrans.Notification

  @server_key "SB-Mid-server-testkey123"

  defp sign(order_id, status_code, gross_amount, key \\ @server_key) do
    :sha512
    |> :crypto.hash(order_id <> to_string(status_code) <> to_string(gross_amount) <> key)
    |> Base.encode16(case: :lower)
  end

  defp payload(overrides \\ %{}) do
    base = %{
      "transaction_id" => "txn-abc-123",
      "order_id" => "josjob-11111111-22222222-33333333",
      "gross_amount" => "799000",
      "status_code" => "200",
      "transaction_status" => "settlement",
      "payment_type" => "bank_transfer",
      "fraud_status" => "accept"
    }

    Map.merge(base, overrides)
  end

  defp signed_payload(overrides \\ %{}) do
    p = payload(overrides)
    Map.put(p, "signature_key", sign(p["order_id"], p["status_code"], p["gross_amount"]))
  end

  describe "verify_signature/2" do
    test "accepts a correctly signed notification" do
      assert :ok = Notification.verify_signature(signed_payload(), @server_key)
    end

    test "accepts an integer gross_amount" do
      assert :ok =
               Notification.verify_signature(
                 signed_payload(%{"gross_amount" => 799_000}),
                 @server_key
               )
    end

    test "rejects a tampered gross_amount" do
      # Sign the original payload, THEN change the amount: the signature must
      # no longer match.
      p = signed_payload() |> Map.put("gross_amount", "799001")

      assert {:error, :signature_mismatch} =
               Notification.verify_signature(p, @server_key)
    end

    test "rejects a wrong server key" do
      assert {:error, :signature_mismatch} =
               Notification.verify_signature(signed_payload(), "SB-Mid-server-wrong")
    end

    test "rejects a missing signature_key" do
      assert {:error, :invalid_payload} =
               Notification.verify_signature(payload(), @server_key)
    end

    test "rejects a missing order_id" do
      p = signed_payload() |> Map.delete("order_id")
      assert {:error, :invalid_payload} = Notification.verify_signature(p, @server_key)
    end

    test "rejects an empty server key" do
      assert {:error, :missing_input} =
               Notification.verify_signature(signed_payload(), "")
    end
  end

  describe "successful?/1" do
    test "settlement with status_code 200 and fraud accept is successful" do
      assert Notification.successful?(payload())
    end

    test "capture with status_code 200 and fraud accept is successful" do
      assert Notification.successful?(payload(%{"transaction_status" => "capture"}))
    end

    test "settlement without fraud_status (VA/QRIS) is successful" do
      p = payload() |> Map.delete("fraud_status")
      assert Notification.successful?(p)
    end

    test "non-200 status_code is not successful" do
      refute Notification.successful?(payload(%{"status_code" => "201"}))
    end

    test "capture with fraud challenge is not successful" do
      p = payload(%{"transaction_status" => "capture", "fraud_status" => "challenge"})
      refute Notification.successful?(p)
    end

    test "capture with fraud deny is not successful" do
      p = payload(%{"transaction_status" => "capture", "fraud_status" => "deny"})
      refute Notification.successful?(p)
    end

    test "pending is not successful" do
      refute Notification.successful?(payload(%{"transaction_status" => "pending"}))
    end

    test "deny / expire / cancel are not successful" do
      for status <- ["deny", "expire", "cancel"] do
        refute Notification.successful?(payload(%{"transaction_status" => status}))
      end
    end
  end

  describe "event_id/1" do
    test "combines transaction_id and transaction_status" do
      assert Notification.event_id(payload()) == "txn-abc-123:settlement"
    end

    test "nil when either part is missing" do
      assert Notification.event_id(payload() |> Map.delete("transaction_id")) == nil
      assert Notification.event_id(payload() |> Map.delete("transaction_status")) == nil
    end
  end

  describe "gross_amount/1" do
    test "passes integers through" do
      assert Notification.gross_amount(%{"gross_amount" => 799_000}) == 799_000
    end

    test "parses numeric strings" do
      assert Notification.gross_amount(%{"gross_amount" => "799000"}) == 799_000
    end

    test "nil for non-numeric values" do
      assert Notification.gross_amount(%{"gross_amount" => "abc"}) == nil
      assert Notification.gross_amount(%{}) == nil
    end
  end

  test "order_id/1 returns the merchant order id" do
    assert Notification.order_id(payload()) == "josjob-11111111-22222222-33333333"
    assert Notification.order_id(%{}) == nil
  end
end

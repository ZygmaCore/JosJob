defmodule Josjob.Payments.Midtrans.ClientTest do
  use ExUnit.Case, async: false

  alias Josjob.Payments.Midtrans.Client

  @app :josjob
  @key Josjob.Payments.Midtrans

  setup do
    previous = Application.get_env(@app, @key, [])
    on_exit(fn -> Application.put_env(@app, @key, previous) end)
    :ok
  end

  defp put_config(opts) do
    Application.put_env(
      @app,
      @key,
      Keyword.merge([server_key: "SB-Mid-server-test", client_key: "SB-Mid-client-test"], opts)
    )
  end

  describe "build_order_id/2" do
    test "format is josjob-<8hex>-<8hex>-<8hex> and within the 50-char limit" do
      class_id = "11111111-2222-3333-4444-555555555555"
      user_id = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"

      order_id = Client.build_order_id(class_id, user_id)

      assert order_id =~ ~r/^josjob-[0-9a-f]{8}-[0-9a-f]{8}-[0-9a-f]{8}$/
      assert String.starts_with?(order_id, "josjob-11111111-aaaaaaaa-")
      assert String.length(order_id) <= 50
    end

    test "two calls produce different order ids (random segment)" do
      id1 =
        Client.build_order_id(
          "11111111-2222-3333-4444-555555555555",
          "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
        )

      id2 =
        Client.build_order_id(
          "11111111-2222-3333-4444-555555555555",
          "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
        )

      assert id1 != id2
    end

    test "nil ids still produce a valid order id" do
      order_id = Client.build_order_id(nil, nil)
      assert order_id =~ ~r/^josjob-[0-9a-f]{8}-[0-9a-f]{8}-[0-9a-f]{8}$/
    end
  end

  describe "base_url/0" do
    test "sandbox by default" do
      put_config(is_production: false, api_base: nil)
      assert Client.base_url() == "https://app.sandbox.midtrans.com"
    end

    test "production when is_production is true" do
      put_config(is_production: true, api_base: nil)
      assert Client.base_url() == "https://app.midtrans.com"
    end

    test "api_base overrides the environment default" do
      put_config(is_production: true, api_base: "https://midtrans-mock.test")
      assert Client.base_url() == "https://midtrans-mock.test"
    end
  end

  describe "create_snap_transaction/1 without a server key" do
    test "returns a clear error instead of calling Midtrans" do
      put_config(server_key: nil)

      assert {:error, :missing_midtrans_server_key} =
               Client.create_snap_transaction(%{"transaction_details" => %{}})
    end
  end
end

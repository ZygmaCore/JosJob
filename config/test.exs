import Config

config :josjob, Oban, testing: :manual
config :josjob_rag, :askai_reconcile, false

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
# Skema variabel sama dengan runtime (POSTGRES_*). DB test terpisah
# (josjob_test) + Ecto Sandbox; runtime.exs sengaja melewati :test.
config :josjob, Josjob.Repo,
  username: System.get_env("POSTGRES_USER", "postgres"),
  password: System.get_env("POSTGRES_PASSWORD", "postgres"),
  hostname: System.get_env("POSTGRES_HOST", "localhost"),
  port: String.to_integer(System.get_env("POSTGRES_PORT", "5438")),
  database: "josjob_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

if socket_dir = System.get_env("POSTGRES_SOCKET_DIR") do
  config :josjob, Josjob.Repo, socket_dir: socket_dir
end

# RAG tests must be hermetic: use the deterministic local embeddings and never
# call Gemini. Unit tests that exercise the Gemini client inject a fake HTTP
# client and an explicit `api_key`, so they do not need runtime credentials.
config :josjob_rag, :embeddings,
  provider: :local,
  model: "gemini-embedding-2",
  dimensions: 1536,
  api_key: nil,
  base_url: "https://generativelanguage.googleapis.com"

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :josjob_web, JosjobWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "8Liq1DE+QXJbv3te0RXtcT2R26akjiXLud4+qbdyVHbZ66jccraehdFUbIuK141n",
  server: false

# Print only warnings and errors during test
config :logger, level: :warning

# In test we don't send emails
config :josjob, Josjob.Mailer, adapter: Swoosh.Adapters.Test

# Disable swoosh api client as it is only required for production adapters
config :swoosh, :api_client, false

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

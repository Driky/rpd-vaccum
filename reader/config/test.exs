import Config

# Only in tests, remove the complexity from the password hashing algorithm
config :bcrypt_elixir, :log_rounds, 1

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :rpd_reader, RpdReaderWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "o3vbZFIjpcpkh6OvTZG2zFpEJlvYjl6mpFQS2OrtlabXFwWMLp/FUMfPMTPU4mEF",
  server: false

config :rpd_reader, RpdReader.Repo,
  adapter: Ecto.Adapters.Postgres,
  hostname: "localhost",
  database: "rpd_reader_test",
  username: "postgres",
  password: "postgres",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: 10

config :rpd_reader,
  chapters_dir: Path.expand("../test/support/fixtures/chapters", __DIR__)

config :rpd_reader, RpdReader.Mailer, adapter: Swoosh.Adapters.Test
config :swoosh, :api_client, false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Queue jobs but don't execute them during tests; use assert_enqueued/perform_job for assertions
config :rpd_reader, Oban, testing: :manual

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

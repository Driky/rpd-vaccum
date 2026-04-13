# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :rpd_reader, :scopes,
  user: [
    default: true,
    module: RpdReader.Accounts.Scope,
    assign_key: :current_scope,
    access_path: [:user, :id],
    schema_key: :user_id,
    schema_type: :id,
    schema_table: :users,
    test_data_fixture: RpdReader.AccountsFixtures,
    test_setup_helper: :register_and_log_in_user
  ]

config :rpd_reader,
  generators: [timestamp_type: :utc_datetime],
  chapters_dir: Path.expand("../../chapters", __DIR__),
  scrapper_dir: Path.expand("../../scrapper", __DIR__),
  ecto_repos: [RpdReader.Repo],
  pdf_extractor: RpdReader.PdfExtractor.Pdftohtml,
  pdf_processor: RpdReader.PdfProcessor.HtmlAware

config :rpd_reader, RpdReader.Repo,
  adapter: Ecto.Adapters.Postgres,
  pool_size: 5

# Mailer — configure adapter per environment
config :rpd_reader, RpdReader.Mailer, adapter: Swoosh.Adapters.Local

# Passkey / WebAuthn RP
config :wax_,
  origin: "http://localhost:4000",
  rp_id: "localhost"

# Configure the endpoint
config :rpd_reader, RpdReaderWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: RpdReaderWeb.ErrorHTML, json: RpdReaderWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: RpdReader.PubSub,
  live_view: [signing_salt: "iP9a2MAM"]

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  rpd_reader: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.1.12",
  rpd_reader: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__)
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Oban background job configuration
config :rpd_reader, Oban,
  repo: RpdReader.Repo,
  queues: [
    rapid_fetch: 2,
    madara_fetch: 3,
    discovery: 1,
    parse: 20,
    store: 10,
    pdf_import: 2
  ],
  plugins: [
    {Oban.Plugins.Pruner, max_age: 60 * 60 * 24},
    {Oban.Plugins.Cron,
     crontab: [
       {"@daily", RpdReader.Scrapper.Workers.LogRetention}
     ]}
  ]

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"

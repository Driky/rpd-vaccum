defmodule RpdReader.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      RpdReaderWeb.Telemetry,
      RpdReader.Repo,
      {DNSCluster, query: Application.get_env(:rpd_reader, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: RpdReader.PubSub},
      {Oban, oban_config()},
      RpdReader.Scrapper.ObanJobNotifier,
      {RpdReader.Backup, []},
      RpdReaderWeb.Endpoint
    ]

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: RpdReader.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp oban_config do
    Application.fetch_env!(:rpd_reader, Oban)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    RpdReaderWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end

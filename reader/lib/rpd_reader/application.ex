defmodule RpdReader.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    goth_child =
      case Application.get_env(:rpd_reader, :backup, [])
           |> Keyword.get(:gdrive_service_account_path) do
        nil ->
          []

        path ->
          if File.exists?(path) do
            credentials = path |> File.read!() |> Jason.decode!()

            source =
              {:service_account, credentials,
               scopes: ["https://www.googleapis.com/auth/drive.file"]}

            [{Goth, name: RpdReader.Goth, source: source}]
          else
            []
          end
      end

    children =
      [
        RpdReaderWeb.Telemetry,
        RpdReader.Repo,
        {DNSCluster, query: Application.get_env(:rpd_reader, :dns_cluster_query) || :ignore},
        {Phoenix.PubSub, name: RpdReader.PubSub},
        {RpdReader.Backup, []}
      ] ++ goth_child ++ [RpdReaderWeb.Endpoint]

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: RpdReader.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    RpdReaderWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end

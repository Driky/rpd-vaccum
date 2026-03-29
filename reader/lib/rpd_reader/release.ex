defmodule RpdReader.Release do
  @moduledoc """
  Release tasks for production deployments.

  Used by the systemd service to run Ecto migrations before starting the server:

      ./bin/rpd_reader eval "RpdReader.Release.migrate()"
  """

  @app :rpd_reader

  @doc "Run all pending Ecto migrations."
  @spec migrate() :: :ok
  def migrate do
    load_app()

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end

    :ok
  end

  defp load_app, do: Application.load(@app)
  defp repos, do: Application.fetch_env!(@app, :ecto_repos)
end

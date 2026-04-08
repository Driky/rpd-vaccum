defmodule RpdReader.Release do
  @moduledoc """
  Release tasks for production deployments.

  The systemd service calls these as `ExecStartPre` steps:

      ./bin/rpd_reader eval "RpdReader.Release.migrate()"
      ./bin/rpd_reader eval "RpdReader.Release.migrate_and_seed()"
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

  @doc """
  Run migrations, seed series/chapters from filesystem, and finalize read_chapters.

  Requires the chapters volume to be mounted. Safe to re-run on every restart —
  all operations are idempotent.

  All steps run inside a single `with_repo` block so the repo stays alive for
  both migrations and seeding. (Calling `migrate/0` separately first would stop
  the repo before `seed/0` gets a chance to use it.)
  """
  @spec migrate_and_seed() :: :ok
  def migrate_and_seed do
    load_app()

    for repo <- repos() do
      {:ok, _, _} =
        Ecto.Migrator.with_repo(repo, fn repo ->
          Ecto.Migrator.run(repo, :up, all: true)
          RpdReader.SeedFromFiles.seed()
          RpdReader.SeedFromFiles.finalize_read_chapters()
        end)
    end

    :ok
  end

  defp load_app, do: Application.load(@app)
  defp repos, do: Application.fetch_env!(@app, :ecto_repos)
end

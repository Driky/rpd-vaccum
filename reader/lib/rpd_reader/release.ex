defmodule RpdReader.Release do
  @moduledoc """
  Release tasks for production deployments.

  The image's start command runs `migrate/0` before it starts the server:

      ./bin/rpd_reader eval "RpdReader.Release.migrate()"

  `migrate_and_seed/0` is retained for manual historical bootstrap only and
  is no longer called automatically on startup. New chapters are written
  directly to the database by the scrapper via ScrapperLive (JSONL pipeline).
  To seed from legacy `.md` files run `mix rpd.seed_from_files` manually.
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
  Run migrations and seed series/chapters from filesystem.

  **Manual use only.** No longer called on automatic startup.
  Use this for initial historical data import or disaster recovery when
  `.md` files are available on disk.

  Requires the chapters volume to be mounted. Safe to re-run — all operations
  are idempotent.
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

defmodule Mix.Tasks.Rpd.SeedFromFiles do
  @shortdoc "Seed series and chapters from the chapters filesystem into the database"

  @moduledoc """
  Reads all `chapters/{slug}/*.md` files and upserts corresponding `series` and
  `chapters` rows in SQLite. Idempotent — safe to run after every scraper run.

  After seeding, `finalize_read_chapters/0` is called to backfill `read_chapters`
  rows that still reference the old `series_slug` / `chapter_number` columns.

  ## Usage

      mix rpd.seed_from_files
  """

  use Mix.Task

  @impl Mix.Task
  def run(_args) do
    Mix.Task.run("app.start")

    Mix.shell().info("Seeding series and chapters from filesystem...")
    RpdReader.SeedFromFiles.seed()

    Mix.shell().info("Finalizing read_chapters migration...")
    RpdReader.SeedFromFiles.finalize_read_chapters()

    Mix.shell().info("Done.")
  end
end

defmodule RpdReader.Scrapper.Workers.StoreCover do
  @moduledoc """
  Oban worker that writes a series cover image to disk.

  Reads the raw cover bytes from `scrape_raw_results`, writes the file to
  `chapters/{series_slug}/cover.{ext}`, and calls `Catalog.upsert_series/1`
  to ensure the series record is current.
  """

  use Oban.Worker, queue: :store, max_attempts: 1

  alias RpdReader.Catalog
  alias RpdReader.Catalog.Series
  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.ScrapeRawResult
  alias RpdReader.Scrapper.WorkerHelper

  @chapters_dir Application.compile_env(:rpd_reader, :chapters_dir)

  @impl Oban.Worker
  def perform(%Oban.Job{id: job_id, args: args}) do
    series_id = args["series_id"]
    raw_result_id = args["raw_result_id"]
    ext = args["ext"] || "jpg"
    coordinator_job_id = args["coordinator_job_id"]

    raw = Repo.get!(ScrapeRawResult, raw_result_id)
    series = Repo.get!(Series, series_id)

    cover_filename = "cover.#{ext}"
    series_dir = Path.join(@chapters_dir, series.slug)
    cover_path = Path.join(series_dir, cover_filename)

    :ok = File.mkdir_p(series_dir)
    :ok = File.write(cover_path, raw.raw_data)

    {:ok, _} =
      Catalog.upsert_series(%{slug: series.slug, title: series.title, synopsis: series.synopsis})

    WorkerHelper.log(
      job_id,
      "success",
      "[Cover] Written to #{cover_path}",
      coordinator_job_id
    )

    WorkerHelper.broadcast_state(job_id, :completed, coordinator_job_id)

    :ok
  end
end

defmodule RpdReader.Scrapper.Workers.ScrapeSeriesPage do
  @moduledoc """
  Coordinator Oban worker that kicks off a full series scrape.

  Resolves or creates the series record, then fans out to two parallel child jobs:
  `FetchSeriesMeta` and `FetchChapterList`. Records parent–child relationships in
  `scrape_job_lineage` and returns `:ok` immediately — it does NOT wait for child
  jobs to complete.

  Cover fetching is NOT triggered here. `StoreSeriesMeta` enqueues `FetchCover`
  after the cover URL is known from parsed series metadata (to avoid the 403 that
  occurs when the cover URL is not yet known at scrape start time).
  """

  use Oban.Worker, queue: :discovery, max_attempts: 5

  alias RpdReader.Catalog
  alias RpdReader.Repo
  alias RpdReader.Scrapper.AdapterRegistry
  alias RpdReader.Scrapper.WorkerHelper
  alias RpdReader.Scrapper.Workers.{FetchChapterList, FetchSeriesMeta}

  @impl Oban.Worker
  def perform(%Oban.Job{id: job_id, args: args}) do
    series_url = args["series_url"]
    series_slug = args["series_slug"]
    slug_override = args["slug_override"]

    WorkerHelper.log(job_id, "info", "Starting scrape for #{series_url}", nil)

    adapter_module = AdapterRegistry.for_url(series_url)
    effective_override = if slug_override != nil and slug_override != "", do: slug_override
    effective_slug = effective_override || series_slug || default_slug(series_url)

    {:ok, series} = Catalog.upsert_series(%{slug: effective_slug, title: effective_slug})

    adapter_str = to_string(adapter_module)
    fetch_queue = adapter_module.fetch_queue()

    child_jobs = [
      FetchSeriesMeta.new(
        %{
          "series_id" => series.id,
          "series_url" => series_url,
          "adapter_module" => adapter_str,
          "coordinator_job_id" => job_id
        },
        queue: fetch_queue
      ),
      FetchChapterList.new(
        %{
          "series_id" => series.id,
          "series_url" => series_url,
          "adapter_module" => adapter_str,
          "coordinator_job_id" => job_id
        },
        queue: fetch_queue
      )
    ]

    child_ids =
      Enum.map(child_jobs, fn changeset ->
        {:ok, oban_job} = Oban.insert(changeset)
        oban_job.id
      end)

    now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

    lineage_rows =
      Enum.map(child_ids, fn child_id ->
        %{parent_job_id: job_id, child_job_id: child_id, inserted_at: now}
      end)

    Repo.insert_all("scrape_job_lineage", lineage_rows, on_conflict: :nothing)

    :ok
  end

  defp default_slug(url) do
    url
    |> URI.parse()
    |> Map.get(:path, "/")
    |> Path.basename()
    |> String.replace(~r/[^a-z0-9-]/, "-")
    |> String.trim("-")
  end
end

defmodule RpdReader.Scrapper.Workers.FetchCover do
  @moduledoc """
  Oban worker that fetches a series cover image.

  Reads `cover_url` and `adapter_module` from job args, calls the adapter's
  `fetch_cover/1`, persists the raw bytes to `scrape_raw_results` with
  `artifact_type = 'cover'`, and enqueues `StoreCover`.
  """

  use Oban.Worker, queue: :rapid_fetch, max_attempts: 5

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.ScrapeRawResult
  alias RpdReader.Scrapper.WorkerHelper

  @impl Oban.Worker
  def perform(%Oban.Job{id: job_id, args: %{"adapter_module" => nil} = args}) do
    coordinator_job_id = args["coordinator_job_id"]

    WorkerHelper.log(
      job_id,
      "error",
      "[Cover] Missing adapter_module — cannot fetch",
      coordinator_job_id
    )

    WorkerHelper.broadcast_state(job_id, :discarded, coordinator_job_id)
    {:error, "missing adapter_module"}
  end

  def perform(%Oban.Job{id: job_id, args: args}) do
    series_id = args["series_id"]
    cover_url = args["cover_url"]
    adapter_module = args["adapter_module"] |> String.to_existing_atom()
    coordinator_job_id = args["coordinator_job_id"]

    WorkerHelper.log(job_id, "info", "[Cover] Fetching from #{cover_url}", coordinator_job_id)

    case adapter_module.fetch_cover(cover_url) do
      {:ok, bytes, ext} ->
        {:ok, raw} =
          %ScrapeRawResult{}
          |> ScrapeRawResult.changeset(%{
            oban_job_id: job_id,
            artifact_type: "cover",
            series_id: series_id,
            adapter_module: to_string(adapter_module),
            url: cover_url,
            raw_data: bytes,
            fetched_at: DateTime.utc_now()
          })
          |> Repo.insert()

        kb = div(byte_size(bytes), 1024)

        WorkerHelper.log(
          job_id,
          "info",
          "[Cover] Stored (id=#{raw.id}, ext=#{ext}, #{kb} KB)",
          coordinator_job_id
        )

        {:ok, _} =
          RpdReader.Scrapper.Workers.StoreCover.new(%{
            "series_id" => series_id,
            "raw_result_id" => raw.id,
            "ext" => ext,
            "coordinator_job_id" => coordinator_job_id
          })
          |> Oban.insert()

        WorkerHelper.broadcast_state(job_id, :completed, coordinator_job_id)

        :ok

      {:error, reason} ->
        WorkerHelper.log(
          job_id,
          "error",
          "[Cover] Fetch failed: #{inspect(reason)}",
          coordinator_job_id
        )

        WorkerHelper.broadcast_state(job_id, :discarded, coordinator_job_id)
        {:error, reason}
    end
  end
end

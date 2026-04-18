defmodule RpdReader.Scrapper.Workers.ParseSeriesMeta do
  @moduledoc """
  Oban worker that parses raw series metadata HTML into structured data.

  Reads the raw result row referenced by `raw_result_id`, calls the adapter's
  `parse_series_meta/1`, persists the structured output to `scrape_parsed_results`,
  and enqueues `StoreSeriesMeta` for the next pipeline phase.
  """

  use Oban.Worker, queue: :parse, max_attempts: 1

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.{ScrapeParsedResult, ScrapeRawResult}
  alias RpdReader.Scrapper.WorkerHelper

  @impl Oban.Worker
  def perform(%Oban.Job{id: job_id, args: args}) do
    series_id = args["series_id"]
    raw_result_id = args["raw_result_id"]
    coordinator_job_id = args["coordinator_job_id"]

    raw = Repo.get!(ScrapeRawResult, raw_result_id)
    adapter_module = raw.adapter_module |> String.to_existing_atom()

    {:ok, parsed_data} = adapter_module.parse_series_meta(raw.raw_data)

    title = parsed_data[:title] || "(unknown)"

    WorkerHelper.log(
      job_id,
      "success",
      "[Series meta] Parsed — \"#{title}\"",
      coordinator_job_id
    )

    {:ok, parsed} =
      %ScrapeParsedResult{}
      |> ScrapeParsedResult.changeset(%{
        oban_job_id: job_id,
        raw_result_id: raw_result_id,
        parsed_data: parsed_data,
        parsed_at: DateTime.utc_now()
      })
      |> Repo.insert()

    {:ok, store_job} =
      RpdReader.Scrapper.Workers.StoreSeriesMeta.new(%{
        "series_id" => series_id,
        "parsed_result_id" => parsed.id,
        "coordinator_job_id" => coordinator_job_id
      })
      |> Oban.insert()

    WorkerHelper.record_lineage(job_id, store_job.id)
    WorkerHelper.broadcast_state(job_id, :completed, coordinator_job_id)

    :ok
  end
end

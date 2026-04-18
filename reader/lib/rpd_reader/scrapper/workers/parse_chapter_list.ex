defmodule RpdReader.Scrapper.Workers.ParseChapterList do
  @moduledoc """
  Oban worker that parses a raw chapter list into structured data.

  Reads the raw result row for `raw_result_id`, calls the adapter's
  `parse_chapter_list/1`, persists the result to `scrape_parsed_results`,
  and enqueues `SpawnChapterFetch` to schedule per-chapter fetch jobs.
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

    {:ok, chapter_list} = adapter_module.parse_chapter_list(raw.raw_data)

    WorkerHelper.log(
      job_id,
      "success",
      "[Chapter list] Parsed #{length(chapter_list)} chapters",
      coordinator_job_id
    )

    # Wrap list in a map (Ecto :map type doesn't accept plain lists)
    parsed_list = Enum.map(chapter_list, &stringify_keys/1)

    {:ok, parsed} =
      %ScrapeParsedResult{}
      |> ScrapeParsedResult.changeset(%{
        oban_job_id: job_id,
        raw_result_id: raw_result_id,
        parsed_data: %{"chapters" => parsed_list},
        parsed_at: DateTime.utc_now()
      })
      |> Repo.insert()

    {:ok, spawn_job} =
      RpdReader.Scrapper.Workers.SpawnChapterFetch.new(%{
        "series_id" => series_id,
        "parsed_result_id" => parsed.id,
        "adapter_module" => to_string(adapter_module),
        "coordinator_job_id" => coordinator_job_id
      })
      |> Oban.insert()

    WorkerHelper.record_lineage(job_id, spawn_job.id)
    WorkerHelper.broadcast_state(job_id, :completed, coordinator_job_id)

    :ok
  end

  defp stringify_keys(map) when is_map(map) do
    Map.new(map, fn {k, v} -> {to_string(k), v} end)
  end
end

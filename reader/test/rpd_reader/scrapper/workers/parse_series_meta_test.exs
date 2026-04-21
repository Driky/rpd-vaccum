defmodule RpdReader.Scrapper.Workers.ParseSeriesMetaTest do
  use RpdReader.DataCase, async: false
  use Oban.Testing, repo: RpdReader.Repo

  import Ecto.Query
  import RpdReader.CatalogFixtures

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.{ScrapeJobLog, ScrapeParsedResult, ScrapeRawResult}
  alias RpdReader.Scrapper.Workers.ParseSeriesMeta

  @test_adapter "Elixir.RpdReader.Scrapper.TestAdapter"

  setup do
    series = series_fixture(%{slug: "test-parse-series-meta"})

    {:ok, raw} =
      %ScrapeRawResult{}
      |> ScrapeRawResult.changeset(%{
        oban_job_id: System.unique_integer([:positive]),
        artifact_type: "series_meta",
        series_id: series.id,
        adapter_module: @test_adapter,
        url: "https://rapd.io/series/test-series",
        raw_data: "<html>...</html>",
        fetched_at: DateTime.utc_now()
      })
      |> Repo.insert()

    {:ok, series: series, raw: raw}
  end

  defp job_args(series, raw) do
    %{
      "series_id" => series.id,
      "raw_result_id" => raw.id
    }
  end

  describe "perform/1" do
    test "reads the raw result row and calls adapter's parse_series_meta", %{
      series: series,
      raw: raw
    } do
      job_id = System.unique_integer([:positive])
      job = %Oban.Job{id: job_id, args: job_args(series, raw)}

      assert :ok = ParseSeriesMeta.perform(job)
    end

    test "inserts a scrape_parsed_results row linked to the raw result", %{
      series: series,
      raw: raw
    } do
      job_id = System.unique_integer([:positive])
      job = %Oban.Job{id: job_id, args: job_args(series, raw)}

      :ok = ParseSeriesMeta.perform(job)

      parsed = Repo.one!(from(p in ScrapeParsedResult, where: p.raw_result_id == ^raw.id))
      assert parsed.oban_job_id == job_id
      assert is_map(parsed.parsed_data)
    end

    test "enqueues StoreSeriesMeta job on success", %{series: series, raw: raw} do
      job = %Oban.Job{id: System.unique_integer([:positive]), args: job_args(series, raw)}

      :ok = ParseSeriesMeta.perform(job)

      assert_enqueued(
        worker: RpdReader.Scrapper.Workers.StoreSeriesMeta,
        args: %{"series_id" => series.id}
      )
    end

    test "StoreSeriesMeta child job carries coordinator_job_id", %{series: series, raw: raw} do
      coordinator_id = System.unique_integer([:positive])

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: Map.put(job_args(series, raw), "coordinator_job_id", coordinator_id)
      }

      :ok = ParseSeriesMeta.perform(job)

      assert_enqueued(
        worker: RpdReader.Scrapper.Workers.StoreSeriesMeta,
        args: %{"coordinator_job_id" => coordinator_id}
      )
    end

    test "broadcasts :completed to coordinator topic on success (15.6)", %{
      series: series,
      raw: raw
    } do
      coordinator_id = System.unique_integer([:positive])
      job_id = System.unique_integer([:positive])
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{coordinator_id}")

      job = %Oban.Job{
        id: job_id,
        args: Map.put(job_args(series, raw), "coordinator_job_id", coordinator_id)
      }

      :ok = ParseSeriesMeta.perform(job)

      assert_receive {:job_state, ^coordinator_id, :completed}
    end

    test "logs parsed title at success level", %{series: series, raw: raw} do
      job_id = System.unique_integer([:positive])
      job = %Oban.Job{id: job_id, args: job_args(series, raw)}

      :ok = ParseSeriesMeta.perform(job)

      log =
        Repo.one!(
          from(l in ScrapeJobLog,
            where: l.oban_job_id == ^job_id and l.level == "success"
          )
        )

      assert log.message =~ "[Series meta] Parsed"
    end

    test "records lineage edge ParseSeriesMeta → StoreSeriesMeta", %{series: series, raw: raw} do
      parent_job_id = System.unique_integer([:positive])
      job = %Oban.Job{id: parent_job_id, args: job_args(series, raw)}

      :ok = ParseSeriesMeta.perform(job)

      [child_job] = all_enqueued(worker: RpdReader.Scrapper.Workers.StoreSeriesMeta)

      lineage_count =
        Repo.one(
          from(l in "scrape_job_lineage",
            where: l.parent_job_id == ^parent_job_id and l.child_job_id == ^child_job.id,
            select: count()
          )
        )

      assert lineage_count == 1
    end
  end
end

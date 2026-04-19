defmodule RpdReader.Scrapper.Workers.ParseChapterContentTest do
  use RpdReader.DataCase, async: false
  use Oban.Testing, repo: RpdReader.Repo

  import Ecto.Query
  import RpdReader.CatalogFixtures

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.{ScrapeJobLog, ScrapeParsedResult, ScrapeRawResult}
  alias RpdReader.Scrapper.Workers.ParseChapterContent

  @test_adapter "Elixir.RpdReader.Scrapper.TestAdapter"

  setup do
    series = series_fixture(%{slug: "test-parse-chapter-content"})

    {:ok, raw} =
      %ScrapeRawResult{}
      |> ScrapeRawResult.changeset(%{
        oban_job_id: System.unique_integer([:positive]),
        artifact_type: "chapter_content",
        series_id: series.id,
        chapter_number: 1,
        adapter_module: @test_adapter,
        url: "https://rapd.io/series/test/chapter-1",
        raw_data: "<html><body><p>Test</p></body></html>",
        fetched_at: DateTime.utc_now()
      })
      |> Repo.insert()

    {:ok, series: series, raw: raw}
  end

  defp job_args(series, raw) do
    %{
      "series_id" => series.id,
      "chapter_number" => 1,
      "raw_result_id" => raw.id
    }
  end

  describe "perform/1" do
    test "reads raw row and inserts scrape_parsed_results row", %{series: series, raw: raw} do
      job_id = System.unique_integer([:positive])
      job = %Oban.Job{id: job_id, args: job_args(series, raw)}

      assert :ok = ParseChapterContent.perform(job)

      parsed = Repo.one!(from(p in ScrapeParsedResult, where: p.raw_result_id == ^raw.id))
      assert parsed.oban_job_id == job_id
      assert is_binary(parsed.parsed_data["content"])
    end

    test "enqueues StoreChapterContent job on success", %{series: series, raw: raw} do
      job = %Oban.Job{id: System.unique_integer([:positive]), args: job_args(series, raw)}

      :ok = ParseChapterContent.perform(job)

      assert_enqueued(
        worker: RpdReader.Scrapper.Workers.StoreChapterContent,
        args: %{"series_id" => series.id, "chapter_number" => 1}
      )
    end

    test "is configured with max_attempts: 1" do
      assert ParseChapterContent.__opts__()[:max_attempts] == 1
    end

    test "StoreChapterContent job includes coordinator_job_id", %{series: series, raw: raw} do
      coordinator_id = System.unique_integer([:positive])

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: Map.put(job_args(series, raw), "coordinator_job_id", coordinator_id)
      }

      :ok = ParseChapterContent.perform(job)

      assert_enqueued(
        worker: RpdReader.Scrapper.Workers.StoreChapterContent,
        args: %{"coordinator_job_id" => coordinator_id}
      )
    end

    test "records lineage ParseChapterContent → StoreChapterContent", %{series: series, raw: raw} do
      parent_job_id = System.unique_integer([:positive])
      job = %Oban.Job{id: parent_job_id, args: job_args(series, raw)}

      :ok = ParseChapterContent.perform(job)

      [child_job] = all_enqueued(worker: RpdReader.Scrapper.Workers.StoreChapterContent)

      lineage_count =
        Repo.one(
          from(l in "scrape_job_lineage",
            where: l.parent_job_id == ^parent_job_id and l.child_job_id == ^child_job.id,
            select: count()
          )
        )

      assert lineage_count == 1
    end

    test "logs parsed message at success level", %{series: series, raw: raw} do
      job_id = System.unique_integer([:positive])
      job = %Oban.Job{id: job_id, args: job_args(series, raw)}

      :ok = ParseChapterContent.perform(job)

      log =
        Repo.one!(
          from(l in ScrapeJobLog,
            where: l.oban_job_id == ^job_id and l.level == "success"
          )
        )

      assert log.message =~ "[Chapter 1] Parsed"
      assert log.message =~ "words"
    end
  end
end

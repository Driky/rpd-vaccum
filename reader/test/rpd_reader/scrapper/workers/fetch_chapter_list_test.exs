defmodule RpdReader.Scrapper.Workers.FetchChapterListTest do
  use RpdReader.DataCase, async: false
  use Oban.Testing, repo: RpdReader.Repo

  import Ecto.Query
  import RpdReader.CatalogFixtures

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.{ScrapeJobLog, ScrapeRawResult}
  alias RpdReader.Scrapper.Workers.FetchChapterList

  @test_adapter "Elixir.RpdReader.Scrapper.TestAdapter"

  setup do
    series = series_fixture(%{slug: "test-fetch-chapter-list"})
    {:ok, series: series}
  end

  defp job_args(series) do
    %{
      "series_id" => series.id,
      "series_url" => "https://rapd.io/series/test-series",
      "adapter_module" => @test_adapter
    }
  end

  describe "perform/1" do
    test "inserts scrape_raw_results row for artifact_type chapter_list", %{series: series} do
      job = %Oban.Job{id: System.unique_integer([:positive]), args: job_args(series)}

      assert :ok = FetchChapterList.perform(job)

      raw =
        Repo.one!(
          from(r in ScrapeRawResult,
            where: r.series_id == ^series.id and r.artifact_type == "chapter_list"
          )
        )

      assert raw.adapter_module == @test_adapter
    end

    test "writes at least one row to scrape_job_logs", %{series: series} do
      job_id = System.unique_integer([:positive])
      job = %Oban.Job{id: job_id, args: job_args(series)}

      :ok = FetchChapterList.perform(job)

      logs = Repo.all(from(l in ScrapeJobLog, where: l.oban_job_id == ^job_id))
      assert logs != []
    end

    test "enqueues ParseChapterList job on success", %{series: series} do
      job = %Oban.Job{id: System.unique_integer([:positive]), args: job_args(series)}

      :ok = FetchChapterList.perform(job)

      assert_enqueued(
        worker: RpdReader.Scrapper.Workers.ParseChapterList,
        args: %{"series_id" => series.id}
      )
    end
  end
end

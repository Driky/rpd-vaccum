defmodule RpdReader.Scrapper.Workers.FetchChapterContentTest do
  use RpdReader.DataCase, async: false
  use Oban.Testing, repo: RpdReader.Repo

  import Ecto.Query
  import RpdReader.CatalogFixtures

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.{ScrapeJobLog, ScrapeRawResult}
  alias RpdReader.Scrapper.Workers.FetchChapterContent

  @test_adapter "Elixir.RpdReader.Scrapper.TestAdapter"

  setup do
    series = series_fixture(%{slug: "test-fetch-chapter-content"})
    {:ok, series: series}
  end

  defp job_args(series) do
    %{
      "series_id" => series.id,
      "chapter_number" => 1,
      "chapter_url" => "https://rapd.io/series/test-series/chapter-1",
      "adapter_module" => @test_adapter
    }
  end

  describe "perform/1" do
    test "inserts scrape_raw_results row for artifact_type chapter_content", %{series: series} do
      job = %Oban.Job{id: System.unique_integer([:positive]), args: job_args(series)}

      assert :ok = FetchChapterContent.perform(job)

      raw =
        Repo.one!(
          from(r in ScrapeRawResult,
            where:
              r.series_id == ^series.id and r.artifact_type == "chapter_content" and
                r.chapter_number == 1
          )
        )

      assert raw.adapter_module == @test_adapter
    end

    test "writes at least one row to scrape_job_logs", %{series: series} do
      job_id = System.unique_integer([:positive])
      job = %Oban.Job{id: job_id, args: job_args(series)}

      :ok = FetchChapterContent.perform(job)

      logs = Repo.all(from(l in ScrapeJobLog, where: l.oban_job_id == ^job_id))
      assert logs != []
    end

    test "enqueues ParseChapterContent job on success", %{series: series} do
      job = %Oban.Job{id: System.unique_integer([:positive]), args: job_args(series)}

      :ok = FetchChapterContent.perform(job)

      assert_enqueued(
        worker: RpdReader.Scrapper.Workers.ParseChapterContent,
        args: %{"series_id" => series.id, "chapter_number" => 1}
      )
    end

    test "is configured with max_attempts: 5" do
      assert FetchChapterContent.__opts__()[:max_attempts] == 5
    end

    test "broadcasts log on coordinator channel when coordinator_job_id is set", %{series: series} do
      coordinator_id = System.unique_integer([:positive])
      job_id = System.unique_integer([:positive])
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{coordinator_id}")

      job = %Oban.Job{
        id: job_id,
        args: Map.put(job_args(series), "coordinator_job_id", coordinator_id)
      }

      :ok = FetchChapterContent.perform(job)

      assert_received {:scrape_log, ^coordinator_id, %{message: _}}
    end

    test "ParseChapterContent job includes coordinator_job_id", %{series: series} do
      coordinator_id = System.unique_integer([:positive])

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: Map.put(job_args(series), "coordinator_job_id", coordinator_id)
      }

      :ok = FetchChapterContent.perform(job)

      assert_enqueued(
        worker: RpdReader.Scrapper.Workers.ParseChapterContent,
        args: %{"coordinator_job_id" => coordinator_id}
      )
    end

    test "records lineage FetchChapterContent → ParseChapterContent", %{series: series} do
      parent_job_id = System.unique_integer([:positive])

      job = %Oban.Job{
        id: parent_job_id,
        args: job_args(series)
      }

      :ok = FetchChapterContent.perform(job)

      [child_job] = all_enqueued(worker: RpdReader.Scrapper.Workers.ParseChapterContent)

      lineage_count =
        Repo.one(
          from(l in "scrape_job_lineage",
            where: l.parent_job_id == ^parent_job_id and l.child_job_id == ^child_job.id,
            select: count()
          )
        )

      assert lineage_count == 1
    end

    # task 2.7
    test "nil adapter_module returns error and logs error", %{series: series} do
      job_id = System.unique_integer([:positive])

      job = %Oban.Job{
        id: job_id,
        args: %{
          "series_id" => series.id,
          "chapter_number" => 1,
          "chapter_url" => "https://example.com/chapter-1",
          "chapter_title" => "Chapter 1",
          "adapter_module" => nil
        }
      }

      assert {:error, "missing adapter_module"} = FetchChapterContent.perform(job)

      logs =
        Repo.all(from(l in ScrapeJobLog, where: l.oban_job_id == ^job_id and l.level == "error"))

      assert logs != []
    end
  end
end

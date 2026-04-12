defmodule RpdReader.Scrapper.Workers.ScrapeSeriesPageTest do
  use RpdReader.DataCase, async: false
  use Oban.Testing, repo: RpdReader.Repo

  import Ecto.Query

  alias RpdReader.Repo

  alias RpdReader.Scrapper.Workers.{
    FetchChapterList,
    FetchCover,
    FetchSeriesMeta,
    ScrapeSeriesPage
  }

  @test_url "https://rapd.io/series/test-coordinator"

  describe "perform/1" do
    test "enqueues FetchSeriesMeta, FetchCover, and FetchChapterList jobs" do
      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_url" => @test_url,
          "series_slug" => "test-coordinator"
        }
      }

      :ok = ScrapeSeriesPage.perform(job)

      assert_enqueued(worker: FetchSeriesMeta, args: %{"series_url" => @test_url})
      assert_enqueued(worker: FetchCover)
      assert_enqueued(worker: FetchChapterList, args: %{"series_url" => @test_url})
    end

    test "inserts three lineage rows (one per child job)" do
      parent_job_id = System.unique_integer([:positive])

      job = %Oban.Job{
        id: parent_job_id,
        args: %{
          "series_url" => @test_url,
          "series_slug" => "test-coordinator-lineage"
        }
      }

      :ok = ScrapeSeriesPage.perform(job)

      lineage_count =
        Repo.one(
          from(l in "scrape_job_lineage",
            where: l.parent_job_id == ^parent_job_id,
            select: count()
          )
        )

      assert lineage_count == 3
    end

    test "transitions to completed immediately (returns :ok without waiting for children)" do
      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_url" => @test_url,
          "series_slug" => "test-coordinator-completes"
        }
      }

      assert :ok = ScrapeSeriesPage.perform(job)
    end

    test "child jobs carry coordinator_job_id equal to the parent job id" do
      parent_job_id = System.unique_integer([:positive])

      job = %Oban.Job{
        id: parent_job_id,
        args: %{
          "series_url" => @test_url,
          "series_slug" => "test-coordinator-id"
        }
      }

      :ok = ScrapeSeriesPage.perform(job)

      assert_enqueued(worker: FetchSeriesMeta, args: %{"coordinator_job_id" => parent_job_id})
      assert_enqueued(worker: FetchCover, args: %{"coordinator_job_id" => parent_job_id})
      assert_enqueued(worker: FetchChapterList, args: %{"coordinator_job_id" => parent_job_id})
    end
  end
end

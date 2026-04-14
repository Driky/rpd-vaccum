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
    test "enqueues exactly FetchSeriesMeta and FetchChapterList — no FetchCover" do
      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_url" => @test_url,
          "series_slug" => "test-coordinator"
        }
      }

      :ok = ScrapeSeriesPage.perform(job)

      assert_enqueued(worker: FetchSeriesMeta, args: %{"series_url" => @test_url})
      assert_enqueued(worker: FetchChapterList, args: %{"series_url" => @test_url})
      refute_enqueued(worker: FetchCover)
    end

    test "inserts two lineage rows (one per child job)" do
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

      assert lineage_count == 2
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
      assert_enqueued(worker: FetchChapterList, args: %{"coordinator_job_id" => parent_job_id})
    end

    test "blank slug_override falls back to URL-derived slug (15.4)" do
      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_url" => "https://example.com/series/my-series/",
          "slug_override" => ""
        }
      }

      assert :ok = ScrapeSeriesPage.perform(job)

      assert_enqueued(
        worker: FetchSeriesMeta,
        args: %{"series_url" => "https://example.com/series/my-series/"}
      )
    end

    test "nil slug_override falls back to URL-derived slug (15.4)" do
      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_url" => "https://example.com/series/my-series",
          "slug_override" => nil
        }
      }

      assert :ok = ScrapeSeriesPage.perform(job)

      assert_enqueued(
        worker: FetchSeriesMeta,
        args: %{"series_url" => "https://example.com/series/my-series"}
      )
    end

    test "enqueues FetchSeriesMeta and FetchChapterList in :madara_fetch queue for a Madara URL (16.7)" do
      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_url" => "https://webnoveltranslations.com/series/my-novel/",
          "series_slug" => "my-novel"
        }
      }

      :ok = ScrapeSeriesPage.perform(job)

      assert_enqueued(worker: FetchSeriesMeta, queue: "madara_fetch")
      assert_enqueued(worker: FetchChapterList, queue: "madara_fetch")
    end

    test "enqueues FetchSeriesMeta and FetchChapterList in :rapid_fetch queue for a RAPID URL (16.7)" do
      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_url" => "https://rapd.io/series/test-queue-routing",
          "series_slug" => "test-queue-routing"
        }
      }

      :ok = ScrapeSeriesPage.perform(job)

      assert_enqueued(worker: FetchSeriesMeta, queue: "rapid_fetch")
      assert_enqueued(worker: FetchChapterList, queue: "rapid_fetch")
    end

    test "emits an initial log message with the series URL before any other work (15.4)" do
      job_id = System.unique_integer([:positive])
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{job_id}")

      job = %Oban.Job{
        id: job_id,
        args: %{
          "series_url" => @test_url,
          "series_slug" => "test-initial-log"
        }
      }

      :ok = ScrapeSeriesPage.perform(job)

      log_messages =
        for _ <- 1..10, reduce: [] do
          acc ->
            receive do
              {:scrape_log, ^job_id, %{message: msg}} -> [msg | acc]
            after
              0 -> acc
            end
        end

      assert Enum.any?(log_messages, &String.contains?(&1, @test_url))
    end
  end
end

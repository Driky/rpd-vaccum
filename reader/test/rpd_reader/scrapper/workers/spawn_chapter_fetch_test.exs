defmodule RpdReader.Scrapper.Workers.SpawnChapterFetchTest do
  use RpdReader.DataCase, async: false
  use Oban.Testing, repo: RpdReader.Repo

  import Ecto.Query
  import RpdReader.CatalogFixtures

  alias RpdReader.Catalog.Chapter
  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.{ScrapeJobLog, ScrapeParsedResult, ScrapeRawResult}
  alias RpdReader.Scrapper.Workers.{FetchChapterContent, ParseChapterContent, SpawnChapterFetch, StoreChapterContent}

  @test_adapter "Elixir.RpdReader.Scrapper.TestAdapter"

  defp chapter_list_entry(num, url \\ nil) do
    %{
      "chapter_number" => num,
      "title" => "Chapter #{num}",
      "url" => url || "https://example.com/chapter-#{num}",
      "access_type" => "FREE"
    }
  end

  defp chapter_list_entry_with_content(num, content) do
    %{
      "chapter_number" => num,
      "title" => "Chapter #{num}",
      "url" => "https://example.com/chapter-#{num}",
      "access_type" => "FREE",
      "content" => content
    }
  end

  defp insert_parsed_chapter_list(series, chapters) do
    {:ok, raw} =
      %ScrapeRawResult{}
      |> ScrapeRawResult.changeset(%{
        oban_job_id: System.unique_integer([:positive]),
        artifact_type: "chapter_list",
        series_id: series.id,
        adapter_module: @test_adapter,
        url: "https://example.com/series",
        raw_data: "[]",
        fetched_at: DateTime.utc_now()
      })
      |> Repo.insert()

    {:ok, parsed} =
      %ScrapeParsedResult{}
      |> ScrapeParsedResult.changeset(%{
        oban_job_id: System.unique_integer([:positive]),
        raw_result_id: raw.id,
        parsed_data: %{"chapters" => chapters},
        parsed_at: DateTime.utc_now()
      })
      |> Repo.insert()

    parsed
  end

  describe "perform/1" do
    test "enqueues FetchChapterContent for chapters without scrape_raw_results" do
      series = series_fixture(%{slug: "spawn-all-chapters"})
      chapters = Enum.map(1..3, &chapter_list_entry/1)
      parsed = insert_parsed_chapter_list(series, chapters)

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_id" => series.id,
          "parsed_result_id" => parsed.id,
          "adapter_module" => @test_adapter
        }
      }

      :ok = SpawnChapterFetch.perform(job)

      jobs = all_enqueued(worker: FetchChapterContent)
      assert length(jobs) == 3
    end

    test "skips chapters that already have a scrape_raw_results row" do
      series = series_fixture(%{slug: "spawn-skip-existing"})
      chapters = Enum.map(1..3, &chapter_list_entry/1)
      parsed = insert_parsed_chapter_list(series, chapters)

      # Pre-insert raw result for chapter 2
      {:ok, _} =
        %ScrapeRawResult{}
        |> ScrapeRawResult.changeset(%{
          oban_job_id: System.unique_integer([:positive]),
          artifact_type: "chapter_content",
          series_id: series.id,
          chapter_number: 2,
          adapter_module: @test_adapter,
          url: "https://example.com/chapter-2",
          raw_data: "content",
          fetched_at: DateTime.utc_now()
        })
        |> Repo.insert()

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_id" => series.id,
          "parsed_result_id" => parsed.id,
          "adapter_module" => @test_adapter
        }
      }

      :ok = SpawnChapterFetch.perform(job)

      jobs = all_enqueued(worker: FetchChapterContent)
      chapter_numbers = Enum.map(jobs, & &1.args["chapter_number"])
      assert Enum.sort(chapter_numbers) == [1, 3]
    end

    test "records lineage for each enqueued job" do
      series = series_fixture(%{slug: "spawn-lineage"})
      chapters = [chapter_list_entry(1)]
      parsed = insert_parsed_chapter_list(series, chapters)

      parent_job_id = System.unique_integer([:positive])

      job = %Oban.Job{
        id: parent_job_id,
        args: %{
          "series_id" => series.id,
          "parsed_result_id" => parsed.id,
          "adapter_module" => @test_adapter
        }
      }

      :ok = SpawnChapterFetch.perform(job)

      lineage_count =
        Repo.one(
          from(l in "scrape_job_lineage",
            where: l.parent_job_id == ^parent_job_id,
            select: count()
          )
        )

      assert lineage_count == 1
    end

    # task 5.1 — content-present path
    test "enqueues StoreChapterContent (not FetchChapterContent) when chapter has content key" do
      series = series_fixture(%{slug: "spawn-content-present"})
      chapters = [chapter_list_entry_with_content(1, "Once upon a time...")]
      parsed = insert_parsed_chapter_list(series, chapters)

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_id" => series.id,
          "parsed_result_id" => parsed.id,
          "adapter_module" => @test_adapter
        }
      }

      :ok = SpawnChapterFetch.perform(job)

      assert [] == all_enqueued(worker: FetchChapterContent)
      assert [_] = all_enqueued(worker: StoreChapterContent)
    end

    test "inserts scrape_raw_results row with chapter_content and content when chapter has content key" do
      series = series_fixture(%{slug: "spawn-content-raw"})
      content = "Chapter text right here."
      chapters = [chapter_list_entry_with_content(1, content)]
      parsed = insert_parsed_chapter_list(series, chapters)

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_id" => series.id,
          "parsed_result_id" => parsed.id,
          "adapter_module" => @test_adapter
        }
      }

      :ok = SpawnChapterFetch.perform(job)

      raw =
        Repo.one(
          from(r in ScrapeRawResult,
            where:
              r.series_id == ^series.id and
                r.artifact_type == "chapter_content" and
                r.chapter_number == 1
          )
        )

      assert raw != nil
      assert raw.raw_data == content
    end

    # task 5.2 — no-content path unchanged
    test "enqueues FetchChapterContent when chapter has no content key" do
      series = series_fixture(%{slug: "spawn-no-content"})
      chapters = [chapter_list_entry(1)]
      parsed = insert_parsed_chapter_list(series, chapters)

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_id" => series.id,
          "parsed_result_id" => parsed.id,
          "adapter_module" => @test_adapter
        }
      }

      :ok = SpawnChapterFetch.perform(job)

      assert [_] = all_enqueued(worker: FetchChapterContent)
      assert [] == all_enqueued(worker: StoreChapterContent)
    end

    test "FetchChapterContent child jobs carry coordinator_job_id" do
      series = series_fixture(%{slug: "spawn-coordinator-id"})
      coordinator_id = System.unique_integer([:positive])
      chapters = [chapter_list_entry(1)]
      parsed = insert_parsed_chapter_list(series, chapters)

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_id" => series.id,
          "parsed_result_id" => parsed.id,
          "adapter_module" => @test_adapter,
          "coordinator_job_id" => coordinator_id
        }
      }

      :ok = SpawnChapterFetch.perform(job)

      assert_enqueued(
        worker: FetchChapterContent,
        args: %{"coordinator_job_id" => coordinator_id}
      )
    end

    test "logs summary with fetch/reparse/skip counts" do
      series = series_fixture(%{slug: "spawn-summary-log"})
      chapters = Enum.map(1..3, &chapter_list_entry/1)
      parsed = insert_parsed_chapter_list(series, chapters)

      # Pre-insert raw for chapter 1 (raw but no catalog row → reparse)
      Repo.insert!(%ScrapeRawResult{
        oban_job_id: System.unique_integer([:positive]),
        artifact_type: "chapter_content",
        series_id: series.id,
        chapter_number: 1,
        adapter_module: @test_adapter,
        url: "https://example.com/chapter-1",
        raw_data: "content",
        fetched_at: DateTime.utc_now()
      })

      job_id = System.unique_integer([:positive])

      job = %Oban.Job{
        id: job_id,
        args: %{
          "series_id" => series.id,
          "parsed_result_id" => parsed.id,
          "adapter_module" => @test_adapter
        }
      }

      :ok = SpawnChapterFetch.perform(job)

      log =
        Repo.one!(
          from(l in ScrapeJobLog,
            where: l.oban_job_id == ^job_id and l.level == "info",
            order_by: [asc: l.logged_at],
            limit: 1
          )
        )

      assert log.message =~ "[Chapters]"
      assert log.message =~ "2 fetch"
      assert log.message =~ "1 reparse"
      assert log.message =~ "0 skip"
    end

    test "logs per-chapter inline store at success level" do
      series = series_fixture(%{slug: "spawn-inline-log"})
      content = "Once upon a time there was a story."
      chapters = [chapter_list_entry_with_content(1, content)]
      parsed = insert_parsed_chapter_list(series, chapters)

      job_id = System.unique_integer([:positive])

      job = %Oban.Job{
        id: job_id,
        args: %{
          "series_id" => series.id,
          "parsed_result_id" => parsed.id,
          "adapter_module" => @test_adapter
        }
      }

      :ok = SpawnChapterFetch.perform(job)

      logs =
        Repo.all(
          from(l in ScrapeJobLog,
            where: l.oban_job_id == ^job_id and l.level == "success"
          )
        )

      assert Enum.any?(logs, fn l ->
               l.message =~ "[Chapter 1] Stored inline" and l.message =~ "words"
             end)
    end

    # task 5.8 — three-way routing: catalog row → skip
    test "skips chapter that already has a catalog (chapters table) row" do
      series = series_fixture(%{slug: "spawn-skip-catalog"})
      chapters = [chapter_list_entry(1)]
      parsed = insert_parsed_chapter_list(series, chapters)

      chapter_fixture(series, %{global_number: 1})

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_id" => series.id,
          "parsed_result_id" => parsed.id,
          "adapter_module" => @test_adapter
        }
      }

      :ok = SpawnChapterFetch.perform(job)

      assert [] == all_enqueued(worker: FetchChapterContent)
      assert [] == all_enqueued(worker: ParseChapterContent)
    end

    # task 5.9 — three-way routing: raw but no catalog → ParseChapterContent
    test "enqueues ParseChapterContent for chapter with raw result but no catalog row" do
      series = series_fixture(%{slug: "spawn-reparse"})
      chapters = [chapter_list_entry(1)]
      parsed = insert_parsed_chapter_list(series, chapters)

      Repo.insert!(%ScrapeRawResult{
        oban_job_id: System.unique_integer([:positive]),
        artifact_type: "chapter_content",
        series_id: series.id,
        chapter_number: 1,
        adapter_module: @test_adapter,
        url: "https://example.com/chapter-1",
        raw_data: "raw content",
        fetched_at: DateTime.utc_now()
      })

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_id" => series.id,
          "parsed_result_id" => parsed.id,
          "adapter_module" => @test_adapter
        }
      }

      :ok = SpawnChapterFetch.perform(job)

      assert [] == all_enqueued(worker: FetchChapterContent)
      assert [_] = all_enqueued(worker: ParseChapterContent)
    end

    # task 5.10 — three-way routing: neither → FetchChapterContent
    test "enqueues FetchChapterContent for chapter with neither raw nor catalog row" do
      series = series_fixture(%{slug: "spawn-fresh-fetch"})
      chapters = [chapter_list_entry(1)]
      parsed = insert_parsed_chapter_list(series, chapters)

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_id" => series.id,
          "parsed_result_id" => parsed.id,
          "adapter_module" => @test_adapter
        }
      }

      :ok = SpawnChapterFetch.perform(job)

      assert [_] = all_enqueued(worker: FetchChapterContent)
      assert [] == all_enqueued(worker: ParseChapterContent)
    end

    test "broadcasts :completed to coordinator topic on success (15.6)" do
      series = series_fixture(%{slug: "spawn-broadcast"})
      chapters = [chapter_list_entry_with_content(1, "some content")]
      parsed = insert_parsed_chapter_list(series, chapters)

      coordinator_id = System.unique_integer([:positive])
      job_id = System.unique_integer([:positive])
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{coordinator_id}")

      job = %Oban.Job{
        id: job_id,
        args: %{
          "series_id" => series.id,
          "parsed_result_id" => parsed.id,
          "adapter_module" => @test_adapter,
          "coordinator_job_id" => coordinator_id
        }
      }

      :ok = SpawnChapterFetch.perform(job)

      assert_receive {:job_state, ^job_id, :completed}
    end
  end
end

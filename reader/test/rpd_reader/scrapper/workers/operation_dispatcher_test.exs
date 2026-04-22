defmodule RpdReader.Scrapper.Workers.OperationDispatcherTest do
  use RpdReader.DataCase, async: false
  use Oban.Testing, repo: RpdReader.Repo

  import RpdReader.CatalogFixtures

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.{ScrapeParsedResult, ScrapeRawResult}

  import Ecto.Query

  alias RpdReader.Scrapper.Schemas.ScrapeJobLog

  alias RpdReader.Scrapper.Workers.{
    FetchChapterContent,
    FetchChapterList,
    OperationDispatcher,
    ParseChapterContent
  }

  alias RpdReader.Scrapper.Adapters.Rapid

  @test_adapter "Elixir.RpdReader.Scrapper.TestAdapter"

  defp chapter_entry(num) do
    %{
      "chapter_number" => num,
      "title" => "Chapter #{num}",
      "url" => "https://example.com/chapter-#{num}",
      "access_type" => "FREE"
    }
  end

  defp insert_chapter_list(series, chapters) do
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

    {:ok, _parsed} =
      %ScrapeParsedResult{}
      |> ScrapeParsedResult.changeset(%{
        oban_job_id: System.unique_integer([:positive]),
        raw_result_id: raw.id,
        parsed_data: %{"chapters" => chapters},
        parsed_at: DateTime.utc_now()
      })
      |> Repo.insert()

    :ok
  end

  defp insert_chapter_raw(series, chapter_number) do
    Repo.insert!(%ScrapeRawResult{
      oban_job_id: System.unique_integer([:positive]),
      artifact_type: "chapter_content",
      series_id: series.id,
      chapter_number: chapter_number,
      adapter_module: @test_adapter,
      url: "https://example.com/chapter-#{chapter_number}",
      raw_data: "raw html content",
      fetched_at: DateTime.utc_now()
    })
  end

  defp dispatcher_job(series_id, artifact, operation, extra \\ %{}) do
    args =
      Map.merge(
        %{
          "series_id" => series_id,
          "artifact" => artifact,
          "operation" => operation,
          "adapter_module" => @test_adapter,
          "source_url" => "https://example.com/series"
        },
        extra
      )

    %Oban.Job{id: System.unique_integer([:positive]), args: args}
  end

  describe "perform/1" do
    # task 5.1
    test "chapter_list + fetch enqueues FetchChapterList" do
      series = series_fixture(%{slug: "od-cl-fetch"})

      :ok = OperationDispatcher.perform(dispatcher_job(series.id, "chapter_list", "fetch"))

      assert [_] = all_enqueued(worker: FetchChapterList)
    end

    # task 5.2
    test "chapters + fetch + all enqueues one FetchChapterContent per chapter" do
      series = series_fixture(%{slug: "od-ch-fetch-all"})
      insert_chapter_list(series, Enum.map(1..3, &chapter_entry/1))

      :ok =
        OperationDispatcher.perform(
          dispatcher_job(series.id, "chapters", "fetch", %{"scope" => "all"})
        )

      jobs = all_enqueued(worker: FetchChapterContent)
      assert length(jobs) == 3
    end

    # task 5.3
    test "chapters + fetch + missing enqueues only chapters without raw results" do
      series = series_fixture(%{slug: "od-ch-fetch-missing"})
      insert_chapter_list(series, Enum.map(1..3, &chapter_entry/1))

      insert_chapter_raw(series, 1)
      insert_chapter_raw(series, 2)

      :ok =
        OperationDispatcher.perform(
          dispatcher_job(series.id, "chapters", "fetch", %{"scope" => "missing"})
        )

      jobs = all_enqueued(worker: FetchChapterContent)
      assert length(jobs) == 1
      assert hd(jobs).args["chapter_number"] == 3
    end

    # task 5.4
    test "chapters + fetch + range enqueues exactly the specified chapter numbers" do
      series = series_fixture(%{slug: "od-ch-fetch-range"})
      insert_chapter_list(series, Enum.map(1..4, &chapter_entry/1))

      :ok =
        OperationDispatcher.perform(
          dispatcher_job(series.id, "chapters", "fetch", %{
            "scope" => "range",
            "chapter_numbers" => [1, 3]
          })
        )

      jobs = all_enqueued(worker: FetchChapterContent)
      numbers = jobs |> Enum.map(& &1.args["chapter_number"]) |> Enum.sort()
      assert numbers == [1, 3]
    end

    # task 5.5
    test "chapters + parse + missing enqueues chapters with raw but no catalog row" do
      series = series_fixture(%{slug: "od-ch-parse-missing"})

      insert_chapter_raw(series, 1)
      insert_chapter_raw(series, 2)
      chapter_fixture(series, %{global_number: 2})

      :ok =
        OperationDispatcher.perform(
          dispatcher_job(series.id, "chapters", "parse", %{"scope" => "missing"})
        )

      jobs = all_enqueued(worker: ParseChapterContent)
      assert length(jobs) == 1
      assert hd(jobs).args["chapter_number"] == 1
    end

    # task 5.6
    test "chapters + parse + range skips chapters without raw results" do
      series = series_fixture(%{slug: "od-ch-parse-range"})

      insert_chapter_raw(series, 1)

      :ok =
        OperationDispatcher.perform(
          dispatcher_job(series.id, "chapters", "parse", %{
            "scope" => "range",
            "chapter_numbers" => [1, 2]
          })
        )

      jobs = all_enqueued(worker: ParseChapterContent)
      assert length(jobs) == 1
      assert hd(jobs).args["chapter_number"] == 1
    end

    # task 5.7
    test "cover + parse fails with unsupported error" do
      series = series_fixture(%{slug: "od-cover-parse"})

      result = OperationDispatcher.perform(dispatcher_job(series.id, "cover", "parse"))

      assert {:error, "unsupported: cover has no parse step"} = result
    end

    # task 1.1
    test "chapter_list + fetch without adapter_module resolves adapter from source_url" do
      series = series_fixture(%{slug: "od-cl-no-adapter"})

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_id" => series.id,
          "artifact" => "chapter_list",
          "operation" => "fetch",
          "source_url" => "https://example.com/series"
        }
      }

      :ok = OperationDispatcher.perform(job)

      [enqueued] = all_enqueued(worker: FetchChapterList)
      assert enqueued.args["adapter_module"] == to_string(Rapid)
    end

    # task 1.1 (source-url-toggle) — nil source_url with parse operation does not crash
    test "parse operation with nil source_url and no adapter_module does not crash" do
      series = series_fixture(%{slug: "od-nil-parse-#{System.unique_integer([:positive])}"})

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_id" => series.id,
          "artifact" => "chapters",
          "operation" => "parse",
          "scope" => "all"
        }
      }

      assert :ok = OperationDispatcher.perform(job)
    end

    # task 2.1 — unplanned exception writes log row before reraise
    test "unplanned exception writes log row and reraises" do
      series = series_fixture(%{slug: "od-rescue-test"})

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_id" => series.id,
          "artifact" => "unknown_artifact",
          "operation" => "unknown_op",
          "adapter_module" => @test_adapter,
          "source_url" => "https://example.com/series"
        }
      }

      assert_raise FunctionClauseError, fn -> OperationDispatcher.perform(job) end

      log_count =
        Repo.aggregate(from(l in ScrapeJobLog, where: l.oban_job_id == ^job.id), :count)

      assert log_count == 1
    end
  end
end

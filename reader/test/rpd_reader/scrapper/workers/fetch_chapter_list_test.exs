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

    test "broadcasts log on coordinator channel when coordinator_job_id is set", %{series: series} do
      coordinator_id = System.unique_integer([:positive])
      job_id = System.unique_integer([:positive])
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{coordinator_id}")

      job = %Oban.Job{
        id: job_id,
        args: Map.put(job_args(series), "coordinator_job_id", coordinator_id)
      }

      :ok = FetchChapterList.perform(job)

      assert_received {:scrape_log, ^coordinator_id, %{message: _}}
    end

    test "ParseChapterList child job carries coordinator_job_id", %{series: series} do
      coordinator_id = System.unique_integer([:positive])

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: Map.put(job_args(series), "coordinator_job_id", coordinator_id)
      }

      :ok = FetchChapterList.perform(job)

      assert_enqueued(
        worker: RpdReader.Scrapper.Workers.ParseChapterList,
        args: %{"coordinator_job_id" => coordinator_id}
      )
    end

    test "broadcasts :completed to coordinator topic on success (15.6)", %{series: series} do
      coordinator_id = System.unique_integer([:positive])
      job_id = System.unique_integer([:positive])
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{coordinator_id}")

      job = %Oban.Job{
        id: job_id,
        args: Map.put(job_args(series), "coordinator_job_id", coordinator_id)
      }

      :ok = FetchChapterList.perform(job)

      assert_receive {:job_state, ^coordinator_id, :completed}
    end

    test "broadcasts :discarded to coordinator topic on fetch error (15.6)", %{series: series} do
      Process.put(:test_adapter_chapter_list_result, {:error, :timeout})
      coordinator_id = System.unique_integer([:positive])
      job_id = System.unique_integer([:positive])
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{coordinator_id}")

      job = %Oban.Job{
        id: job_id,
        args: Map.put(job_args(series), "coordinator_job_id", coordinator_id)
      }

      {:error, :timeout} = FetchChapterList.perform(job)

      assert_receive {:job_state, ^coordinator_id, :discarded}
    end

    test "records lineage edge FetchChapterList → ParseChapterList", %{series: series} do
      parent_job_id = System.unique_integer([:positive])
      job = %Oban.Job{id: parent_job_id, args: job_args(series)}

      :ok = FetchChapterList.perform(job)

      [child_job] = all_enqueued(worker: RpdReader.Scrapper.Workers.ParseChapterList)

      lineage_count =
        Repo.one(
          from(l in "scrape_job_lineage",
            where: l.parent_job_id == ^parent_job_id and l.child_job_id == ^child_job.id,
            select: count()
          )
        )

      assert lineage_count == 1
    end

    # task 2.1
    test "nil adapter_module returns error, logs error, broadcasts :discarded", %{series: series} do
      coordinator_id = System.unique_integer([:positive])
      job_id = System.unique_integer([:positive])
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{coordinator_id}")

      job = %Oban.Job{
        id: job_id,
        args: %{
          "series_id" => series.id,
          "series_url" => "https://example.com",
          "adapter_module" => nil,
          "coordinator_job_id" => coordinator_id
        }
      }

      assert {:error, "missing adapter_module"} = FetchChapterList.perform(job)

      logs =
        Repo.all(from(l in ScrapeJobLog, where: l.oban_job_id == ^job_id and l.level == "error"))

      assert logs != []

      assert_receive {:job_state, ^coordinator_id, :discarded}
    end
  end
end

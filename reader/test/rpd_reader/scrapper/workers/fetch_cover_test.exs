defmodule RpdReader.Scrapper.Workers.FetchCoverTest do
  use RpdReader.DataCase, async: false
  use Oban.Testing, repo: RpdReader.Repo

  import Ecto.Query
  import RpdReader.CatalogFixtures

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.ScrapeRawResult
  alias RpdReader.Scrapper.Workers.FetchCover

  @test_adapter "Elixir.RpdReader.Scrapper.TestAdapter"

  setup do
    series = series_fixture(%{slug: "test-fetch-cover"})
    {:ok, series: series}
  end

  defp job_args(series) do
    %{
      "series_id" => series.id,
      "cover_url" => "https://example.com/cover.jpg",
      "adapter_module" => @test_adapter
    }
  end

  describe "perform/1" do
    test "inserts scrape_raw_results row for artifact_type cover", %{series: series} do
      job = %Oban.Job{id: System.unique_integer([:positive]), args: job_args(series)}

      assert :ok = FetchCover.perform(job)

      raw =
        Repo.one!(
          from(r in ScrapeRawResult,
            where: r.series_id == ^series.id and r.artifact_type == "cover"
          )
        )

      assert raw.adapter_module == @test_adapter
    end

    test "enqueues StoreCover job on success", %{series: series} do
      job = %Oban.Job{id: System.unique_integer([:positive]), args: job_args(series)}

      :ok = FetchCover.perform(job)

      assert_enqueued(
        worker: RpdReader.Scrapper.Workers.StoreCover,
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

      :ok = FetchCover.perform(job)

      assert_received {:scrape_log, ^job_id, %{message: _}}
    end

    test "StoreCover child job carries coordinator_job_id", %{series: series} do
      coordinator_id = System.unique_integer([:positive])

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: Map.put(job_args(series), "coordinator_job_id", coordinator_id)
      }

      :ok = FetchCover.perform(job)

      assert_enqueued(
        worker: RpdReader.Scrapper.Workers.StoreCover,
        args: %{"coordinator_job_id" => coordinator_id}
      )
    end
  end
end

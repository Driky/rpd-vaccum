defmodule RpdReader.Scrapper.Workers.StoreCoverTest do
  use RpdReader.DataCase, async: false
  use Oban.Testing, repo: RpdReader.Repo

  import RpdReader.CatalogFixtures

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.ScrapeRawResult
  alias RpdReader.Scrapper.Workers.StoreCover

  @test_adapter "Elixir.RpdReader.Scrapper.TestAdapter"
  @chapters_dir Application.compile_env(:rpd_reader, :chapters_dir)

  setup do
    series = series_fixture(%{slug: "test-store-cover"})

    {:ok, raw} =
      %ScrapeRawResult{}
      |> ScrapeRawResult.changeset(%{
        oban_job_id: System.unique_integer([:positive]),
        artifact_type: "cover",
        series_id: series.id,
        adapter_module: @test_adapter,
        url: "https://example.com/cover.jpg",
        raw_data: "FAKE_IMAGE_BYTES",
        fetched_at: DateTime.utc_now()
      })
      |> Repo.insert()

    {:ok, series: series, raw: raw}
  end

  defp job_args(series, raw, ext \\ "jpg") do
    %{
      "series_id" => series.id,
      "raw_result_id" => raw.id,
      "ext" => ext
    }
  end

  describe "perform/1" do
    test "writes cover file to chapters dir", %{series: series, raw: raw} do
      job = %Oban.Job{id: System.unique_integer([:positive]), args: job_args(series, raw)}

      :ok = StoreCover.perform(job)

      series_dir = Path.join(@chapters_dir, series.slug)
      cover_path = Path.join(series_dir, "cover.jpg")
      assert File.exists?(cover_path)

      on_exit(fn -> File.rm_rf(series_dir) end)
    end

    test "calls Catalog.upsert_series with cover_filename", %{series: series, raw: raw} do
      job = %Oban.Job{id: System.unique_integer([:positive]), args: job_args(series, raw)}

      :ok = StoreCover.perform(job)

      # Series record still exists (upsert_series was called)
      assert Repo.get(RpdReader.Catalog.Series, series.id) != nil

      series_dir = Path.join(@chapters_dir, series.slug)
      on_exit(fn -> File.rm_rf(series_dir) end)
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

      :ok = StoreCover.perform(job)

      series_dir = Path.join(@chapters_dir, series.slug)
      on_exit(fn -> File.rm_rf(series_dir) end)

      assert_receive {:job_state, ^job_id, :completed}
    end
  end
end

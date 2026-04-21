defmodule RpdReader.Scrapper.Workers.StoreChapterContentTest do
  use RpdReader.DataCase, async: false
  use Oban.Testing, repo: RpdReader.Repo

  import Ecto.Query
  import RpdReader.CatalogFixtures

  alias RpdReader.Catalog
  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.{ScrapeJobLog, ScrapeParsedResult, ScrapeRawResult}
  alias RpdReader.Scrapper.Workers.StoreChapterContent

  @test_adapter "Elixir.RpdReader.Scrapper.TestAdapter"

  defp insert_pipeline_rows(series, content) do
    {:ok, raw} =
      %ScrapeRawResult{}
      |> ScrapeRawResult.changeset(%{
        oban_job_id: System.unique_integer([:positive]),
        artifact_type: "chapter_content",
        series_id: series.id,
        chapter_number: 1,
        adapter_module: @test_adapter,
        url: "https://example.com/chapter-1",
        raw_data: "<html/>",
        fetched_at: DateTime.utc_now()
      })
      |> Repo.insert()

    {:ok, parsed} =
      %ScrapeParsedResult{}
      |> ScrapeParsedResult.changeset(%{
        oban_job_id: System.unique_integer([:positive]),
        raw_result_id: raw.id,
        parsed_data: %{"content" => content},
        parsed_at: DateTime.utc_now()
      })
      |> Repo.insert()

    parsed
  end

  describe "perform/1" do
    test "calls Catalog.upsert_scraped_chapter/2 with chapter data" do
      series = series_fixture(%{slug: "store-chapter-content-upsert"})
      parsed = insert_pipeline_rows(series, "# Chapter 1\n\nContent here.")

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_id" => series.id,
          "chapter_number" => 1,
          "parsed_result_id" => parsed.id,
          "chapter_title" => "Chapter 1"
        }
      }

      :ok = StoreChapterContent.perform(job)

      chapters = Catalog.list_chapters(series.slug)
      assert Enum.any?(chapters, &(&1.number == 1))
    end

    test "is configured with max_attempts: 1" do
      assert StoreChapterContent.__opts__()[:max_attempts] == 1
    end

    test "logs saved message at success level" do
      series = series_fixture(%{slug: "store-chapter-content-log"})
      parsed = insert_pipeline_rows(series, "Three words here.")

      job_id = System.unique_integer([:positive])

      job = %Oban.Job{
        id: job_id,
        args: %{
          "series_id" => series.id,
          "chapter_number" => 1,
          "parsed_result_id" => parsed.id
        }
      }

      :ok = StoreChapterContent.perform(job)

      log =
        Repo.one!(
          from(l in ScrapeJobLog,
            where: l.oban_job_id == ^job_id and l.level == "success"
          )
        )

      assert log.message == "[Chapter 1] Saved to catalog"
    end

    test "broadcasts :completed to coordinator topic on success (15.6)" do
      series = series_fixture(%{slug: "store-chapter-content-broadcast"})
      parsed = insert_pipeline_rows(series, "Chapter content here.")

      coordinator_id = System.unique_integer([:positive])
      job_id = System.unique_integer([:positive])
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{coordinator_id}")

      job = %Oban.Job{
        id: job_id,
        args: %{
          "series_id" => series.id,
          "chapter_number" => 1,
          "parsed_result_id" => parsed.id,
          "chapter_title" => "Chapter 1",
          "coordinator_job_id" => coordinator_id
        }
      }

      :ok = StoreChapterContent.perform(job)

      assert_receive {:job_state, ^coordinator_id, :completed}
    end
  end
end

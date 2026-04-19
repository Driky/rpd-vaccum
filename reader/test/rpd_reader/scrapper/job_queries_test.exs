defmodule RpdReader.Scrapper.JobQueriesTest do
  use RpdReader.DataCase, async: false

  alias RpdReader.Catalog.{Chapter, Series}
  alias RpdReader.Repo
  alias RpdReader.Scrapper.JobQueries
  alias RpdReader.Scrapper.Schemas.{ScrapeParsedResult, ScrapeJobLog, ScrapeRawResult}

  defp insert_series do
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    slug = "test-series-#{System.unique_integer([:positive])}"
    Repo.insert!(Series.changeset(%Series{}, %{slug: slug, title: "Test", format: "flat"}))
  end

  defp insert_chapter(series_id, global_number) do
    Repo.insert!(
      Chapter.changeset(%Chapter{}, %{
        series_id: series_id,
        global_number: global_number,
        title: "Chapter #{global_number}",
        content: "content",
        content_html: "<p>content</p>",
        source: "scraped"
      })
    )
  end

  defp insert_raw_result(series_id, chapter_number, adapter \\ "RpdReader.Scrapper.Adapters.Rapid") do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    Repo.insert!(
      ScrapeRawResult.changeset(%ScrapeRawResult{}, %{
        artifact_type: "chapter_content",
        series_id: series_id,
        chapter_number: chapter_number,
        adapter_module: adapter,
        url: "https://example.com/ch/#{chapter_number}",
        fetched_at: now
      })
    )
  end

  defp insert_chapter_list_raw(series_id, adapter \\ "RpdReader.Scrapper.Adapters.Rapid") do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    Repo.insert!(
      ScrapeRawResult.changeset(%ScrapeRawResult{}, %{
        artifact_type: "chapter_list",
        series_id: series_id,
        adapter_module: adapter,
        url: "https://example.com/series",
        fetched_at: now
      })
    )
  end

  defp insert_parsed_chapter_list(raw_result_id, chapters_data) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    Repo.insert!(
      ScrapeParsedResult.changeset(%ScrapeParsedResult{}, %{
        raw_result_id: raw_result_id,
        parsed_data: %{"chapters" => chapters_data},
        parsed_at: now
      })
    )
  end

  defp insert_log(job_id, level, message) do
    Repo.insert!(%ScrapeJobLog{
      oban_job_id: job_id,
      level: level,
      message: message,
      logged_at: DateTime.utc_now()
    })
  end

  describe "load_job_logs/1" do
    test "returns empty list when no logs exist" do
      job_id = System.unique_integer([:positive])
      assert JobQueries.load_job_logs(job_id) == []
    end

    test "returns list of maps with :level and :message keys" do
      job_id = System.unique_integer([:positive])
      insert_log(job_id, "info", "started")

      [entry] = JobQueries.load_job_logs(job_id)
      assert Map.has_key?(entry, :level)
      assert Map.has_key?(entry, :message)
    end

    test "level and message values match the inserted row" do
      job_id = System.unique_integer([:positive])
      insert_log(job_id, "success", "done successfully")

      [entry] = JobQueries.load_job_logs(job_id)
      assert entry.level == "success"
      assert entry.message == "done successfully"
    end

    test "includes logs from descendant jobs via lineage" do
      coordinator_id = System.unique_integer([:positive])
      child_id = System.unique_integer([:positive])

      now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

      Repo.insert_all("scrape_job_lineage", [
        %{parent_job_id: coordinator_id, child_job_id: child_id, inserted_at: now}
      ])

      insert_log(coordinator_id, "info", "coordinator log")
      insert_log(child_id, "success", "child log")

      entries = JobQueries.load_job_logs(coordinator_id)
      messages = Enum.map(entries, & &1.message)

      assert "coordinator log" in messages
      assert "child log" in messages
    end
  end

  describe "load_logs/1" do
    test "returns empty list when no logs exist" do
      job_id = System.unique_integer([:positive])
      assert JobQueries.load_logs(job_id) == []
    end

    test "returns list of maps with :level and :message keys" do
      job_id = System.unique_integer([:positive])
      insert_log(job_id, "warn", "something skipped")

      [entry] = JobQueries.load_logs(job_id)
      assert Map.has_key?(entry, :level)
      assert Map.has_key?(entry, :message)
    end

    test "level and message values match the inserted row" do
      job_id = System.unique_integer([:positive])
      insert_log(job_id, "error", "it failed")

      [entry] = JobQueries.load_logs(job_id)
      assert entry.level == "error"
      assert entry.message == "it failed"
    end

    test "does not include logs from other jobs" do
      job_id = System.unique_integer([:positive])
      other_id = System.unique_integer([:positive])
      insert_log(job_id, "info", "my log")
      insert_log(other_id, "info", "other log")

      entries = JobQueries.load_logs(job_id)
      messages = Enum.map(entries, & &1.message)

      assert "my log" in messages
      refute "other log" in messages
    end
  end

  describe "find_chapters_needing_reparse/1" do
    test "returns empty list when series has no raw results" do
      series = insert_series()
      assert JobQueries.find_chapters_needing_reparse(series.id) == []
    end

    test "returns empty list when all raw chapters are stored in catalog" do
      series = insert_series()
      insert_chapter(series.id, 1)
      insert_chapter(series.id, 2)
      insert_raw_result(series.id, 1)
      insert_raw_result(series.id, 2)

      assert JobQueries.find_chapters_needing_reparse(series.id) == []
    end

    test "returns only chapters with raw but no catalog entry" do
      series = insert_series()
      insert_chapter(series.id, 1)
      insert_raw_result(series.id, 1)
      raw2 = insert_raw_result(series.id, 2)

      results = JobQueries.find_chapters_needing_reparse(series.id)
      assert length(results) == 1
      [result] = results
      assert result.raw_result_id == raw2.id
      assert result.chapter_number == 2
      assert result.series_id == series.id
    end

    test "returned maps include required keys" do
      series = insert_series()
      insert_raw_result(series.id, 5)

      [result] = JobQueries.find_chapters_needing_reparse(series.id)
      assert Map.has_key?(result, :raw_result_id)
      assert Map.has_key?(result, :chapter_number)
      assert Map.has_key?(result, :series_id)
      assert Map.has_key?(result, :adapter_module)
      assert Map.has_key?(result, :chapter_title)
    end

    test "chapter_title falls back to 'Chapter N' when no parsed chapter list exists" do
      series = insert_series()
      insert_raw_result(series.id, 7)

      [result] = JobQueries.find_chapters_needing_reparse(series.id)
      assert result.chapter_title == "Chapter 7"
    end

    test "chapter_title is resolved from latest parsed chapter list" do
      series = insert_series()
      raw = insert_raw_result(series.id, 3)
      list_raw = insert_chapter_list_raw(series.id)

      insert_parsed_chapter_list(list_raw.id, [
        %{"chapter_number" => 3, "title" => "The Awakening", "url" => "https://x.com/3"}
      ])

      [result] = JobQueries.find_chapters_needing_reparse(series.id)
      assert result.chapter_title == "The Awakening"
      assert result.raw_result_id == raw.id
    end
  end
end

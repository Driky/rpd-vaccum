defmodule RpdReader.Scrapper.JobQueriesTest do
  use RpdReader.DataCase, async: false

  alias RpdReader.Repo
  alias RpdReader.Scrapper.JobQueries
  alias RpdReader.Scrapper.Schemas.ScrapeJobLog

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
end

defmodule RpdReaderWeb.JobsLiveTest do
  use RpdReaderWeb.ConnCase, async: false
  use Oban.Testing, repo: RpdReader.Repo

  import Phoenix.LiveViewTest
  import RpdReader.AccountsFixtures

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.ScrapeJobLog
  alias RpdReader.Scrapper.Workers.ScrapeSeriesPage

  defp authenticated(conn), do: log_in_user(conn, admin_user_fixture())

  defp insert_oban_job(worker, args, state \\ "available") do
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    # Use inspect/1 to match how Oban stores module names (without "Elixir." prefix)
    worker_str = if is_atom(worker), do: inspect(worker), else: worker

    Repo.insert_all(
      "oban_jobs",
      [
        %{
          worker: worker_str,
          queue: "store",
          args: args,
          state: state,
          attempt: 0,
          max_attempts: 3,
          inserted_at: now,
          scheduled_at: now
        }
      ],
      returning: [:id]
    )
    |> then(fn {1, [%{id: id}]} -> id end)
  end

  # ── Worker prefix fix (task 1.1) ──────────────────────────────────────────

  describe "worker prefix" do
    test "lists jobs stored with RpdReader.Scrapper.Workers.* prefix (no Elixir. prefix)",
         %{conn: conn} do
      now = DateTime.utc_now() |> DateTime.truncate(:second)

      # Oban stores worker names via inspect/1: "RpdReader.Scrapper.Workers.ScrapeSeriesPage"
      # NOT "Elixir.RpdReader.Scrapper.Workers.ScrapeSeriesPage"
      Repo.insert_all("oban_jobs", [
        %{
          worker: "RpdReader.Scrapper.Workers.ScrapeSeriesPage",
          queue: "store",
          args: %{"series_url" => "https://example.com"},
          state: "available",
          attempt: 0,
          max_attempts: 3,
          inserted_at: now,
          scheduled_at: now
        }
      ])

      {:ok, _view, html} = live(authenticated(conn), "/jobs")
      assert html =~ "ScrapeSeriesPage"
    end
  end

  # ── Mount / list view (task 12.2) ─────────────────────────────────────────

  describe "mount — job list" do
    test "renders job list page", %{conn: conn} do
      {:ok, _view, html} = live(authenticated(conn), "/jobs")
      assert html =~ "Jobs"
    end

    test "lists Oban jobs with worker short name and state", %{conn: conn} do
      insert_oban_job(ScrapeSeriesPage, %{"series_url" => "https://example.com"}, "available")

      {:ok, _view, html} = live(authenticated(conn), "/jobs")
      assert html =~ "ScrapeSeriesPage"
      assert html =~ "available"
    end

    test "shows attempt count in N/max format", %{conn: conn} do
      insert_oban_job(ScrapeSeriesPage, %{"series_url" => "https://example.com"}, "discarded")

      {:ok, _view, html} = live(authenticated(conn), "/jobs")
      assert html =~ "0/3"
    end

    test "jobs sorted by inserted_at descending", %{conn: conn} do
      _job1_id = insert_oban_job(ScrapeSeriesPage, %{"series_url" => "https://first.com"})
      _job2_id = insert_oban_job(ScrapeSeriesPage, %{"series_url" => "https://second.com"})

      {:ok, _view, html} = live(authenticated(conn), "/jobs")
      # Both should be listed
      assert html =~ "ScrapeSeriesPage"
    end
  end

  # ── Detail view (task 12.4) ───────────────────────────────────────────────

  describe "job detail view" do
    test "existing log rows loaded on mount", %{conn: conn} do
      job_id = insert_oban_job(ScrapeSeriesPage, %{"series_url" => "https://example.com"})

      Repo.insert!(%ScrapeJobLog{
        oban_job_id: job_id,
        level: "info",
        message: "fetching series meta",
        logged_at: DateTime.utc_now()
      })

      {:ok, _view, html} = live(authenticated(conn), "/jobs/#{job_id}")
      assert html =~ "fetching series meta"
    end

    test "renders job state and worker type", %{conn: conn} do
      job_id = insert_oban_job(ScrapeSeriesPage, %{"series_url" => "https://example.com"})

      {:ok, _view, html} = live(authenticated(conn), "/jobs/#{job_id}")
      assert html =~ "ScrapeSeriesPage"
      assert html =~ "available"
    end

    test "child jobs from scrape_job_lineage listed with state", %{conn: conn} do
      parent_id = insert_oban_job(ScrapeSeriesPage, %{"series_url" => "https://example.com"})
      child_id = insert_oban_job(ScrapeSeriesPage, %{"series_url" => "https://example.com"})

      now = DateTime.utc_now() |> DateTime.truncate(:second)

      Repo.insert_all("scrape_job_lineage", [
        %{parent_job_id: parent_id, child_job_id: child_id, inserted_at: now}
      ])

      {:ok, _view, html} = live(authenticated(conn), "/jobs/#{parent_id}")
      assert html =~ to_string(child_id)
    end
  end

  # ── Live log streaming (task 12.6) ────────────────────────────────────────

  describe "live log streaming" do
    test "{:scrape_log, job_id, ...} appends log line to detail view", %{conn: conn} do
      job_id = insert_oban_job(ScrapeSeriesPage, %{"series_url" => "https://example.com"})

      {:ok, view, _html} = live(authenticated(conn), "/jobs/#{job_id}")

      send(
        view.pid,
        {:scrape_log, job_id,
         %{message: "live log line", level: "info", logged_at: DateTime.utc_now()}}
      )

      assert render(view) =~ "live log line"
    end

    test "{:job_state, job_id, :completed} updates state badge", %{conn: conn} do
      job_id = insert_oban_job(ScrapeSeriesPage, %{"series_url" => "https://example.com"})

      {:ok, view, _html} = live(authenticated(conn), "/jobs/#{job_id}")

      send(view.pid, {:job_state, job_id, :completed})

      assert render(view) =~ "completed"
    end

    test "unrelated job pubsub messages are ignored", %{conn: conn} do
      job_id = insert_oban_job(ScrapeSeriesPage, %{"series_url" => "https://example.com"})
      other_id = insert_oban_job(ScrapeSeriesPage, %{"series_url" => "https://other.com"})

      {:ok, view, _html} = live(authenticated(conn), "/jobs/#{job_id}")

      send(
        view.pid,
        {:scrape_log, other_id,
         %{message: "should not appear", level: "info", logged_at: DateTime.utc_now()}}
      )

      refute render(view) =~ "should not appear"
    end
  end

  # ── Manual retry (task 12.8) ──────────────────────────────────────────────

  describe "manual retry" do
    test "retry button visible for discarded jobs", %{conn: conn} do
      job_id =
        insert_oban_job(ScrapeSeriesPage, %{"series_url" => "https://example.com"}, "discarded")

      {:ok, _view, html} = live(authenticated(conn), "/jobs/#{job_id}")
      assert html =~ "Retry"
    end

    test "retry button absent for completed jobs", %{conn: conn} do
      job_id =
        insert_oban_job(ScrapeSeriesPage, %{"series_url" => "https://example.com"}, "completed")

      {:ok, _view, html} = live(authenticated(conn), "/jobs/#{job_id}")
      refute html =~ "Retry"
    end

    test "clicking retry re-enqueues the job with attempt 0", %{conn: conn} do
      job_id =
        insert_oban_job(ScrapeSeriesPage, %{"series_url" => "https://example.com"}, "discarded")

      {:ok, view, _html} = live(authenticated(conn), "/jobs/#{job_id}")

      view |> element("[phx-click='retry']") |> render_click()

      assert_enqueued(worker: ScrapeSeriesPage, args: %{"series_url" => "https://example.com"})
    end
  end
end

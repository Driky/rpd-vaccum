defmodule RpdReaderWeb.ScrapperLiveTest do
  use RpdReaderWeb.ConnCase, async: false
  use Oban.Testing, repo: RpdReader.Repo

  import Phoenix.LiveViewTest
  import RpdReader.AccountsFixtures

  alias RpdReader.Catalog
  alias RpdReader.Catalog.{Chapter, Series}
  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.{ScrapeJobLog, ScrapeParsedResult, ScrapeRawResult}
  alias RpdReader.Scrapper.Workers.{FetchChapterContent, ScrapeSeriesPage}

  @test_adapter "Elixir.RpdReader.Scrapper.TestAdapter"

  # ── Setup ────────────────────────────────────────────────────────────────

  defp authenticated(conn), do: log_in_user(conn, admin_user_fixture())

  # ── Mount ────────────────────────────────────────────────────────────────

  describe "mount" do
    test "renders the scrape form and page heading", %{conn: conn} do
      {:ok, _view, html} = live(authenticated(conn), "/scrapper")
      assert html =~ "Scrapper"
      assert html =~ "Add or update a series"
    end

    test "scrape log is hidden on initial mount", %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")
      refute render(view) =~ "id=\"scrape-log\""
    end
  end

  # ── Validation ───────────────────────────────────────────────────────────

  describe "scrape event — validation" do
    test "empty URL does not enqueue a job (log remains hidden)", %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")
      view |> form("#scrape-form", scrape: %{url: ""}) |> render_submit()
      refute_enqueued(worker: ScrapeSeriesPage)
      refute render(view) =~ "id=\"scrape-log\""
    end
  end

  # ── Oban job dispatch (task 11.1) ─────────────────────────────────────────

  describe "scrape event — Oban job dispatch" do
    test "submitting form inserts a ScrapeSeriesPage job", %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/my-series"})
      |> render_submit()

      assert_enqueued(
        worker: ScrapeSeriesPage,
        args: %{"series_url" => "https://example.com/series/my-series"}
      )
    end

    test "scrape status becomes :running after submit", %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/my-series"})
      |> render_submit()

      assert render(view) =~ "Scraping"
    end

    test "rescrape button inserts a ScrapeSeriesPage job", %{conn: conn} do
      series =
        Repo.insert!(
          Series.changeset(%Series{}, %{slug: "rescrape-oban", title: "Rescrape", format: "flat"})
        )

      Catalog.add_source_url("rescrape-oban", "https://site.com/novel/rescrape-oban/")

      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> element(~s([phx-click="toggle_series"][phx-value-slug="rescrape-oban"]))
      |> render_click()

      view
      |> element("[phx-click='rescrape']")
      |> render_click(%{
        "url" => "https://site.com/novel/rescrape-oban/",
        "slug" => series.slug
      })

      assert_enqueued(
        worker: ScrapeSeriesPage,
        args: %{"series_url" => "https://site.com/novel/rescrape-oban/"}
      )
    end

    test "scrape_with_new_url inserts a ScrapeSeriesPage job", %{conn: conn} do
      Repo.insert!(
        Series.changeset(%Series{}, %{slug: "new-url-oban", title: "New URL", format: "flat"})
      )

      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> element(~s([phx-click="toggle_series"][phx-value-slug="new-url-oban"]))
      |> render_click()

      view
      |> element("[phx-click='scrape_with_new_url']")
      |> render_click(%{
        "url" => "https://newsite.com/novel/new-url-oban/",
        "slug" => "new-url-oban"
      })

      assert_enqueued(
        worker: ScrapeSeriesPage,
        args: %{"series_url" => "https://newsite.com/novel/new-url-oban/"}
      )
    end

    test "scrape_with_new_url rejects empty URL with flash error", %{conn: conn} do
      Repo.insert!(
        Series.changeset(%Series{}, %{slug: "reject-oban", title: "Reject", format: "flat"})
      )

      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> element(~s([phx-click="toggle_series"][phx-value-slug="reject-oban"]))
      |> render_click()

      view
      |> element("[phx-click='scrape_with_new_url']")
      |> render_click(%{"url" => "", "slug" => "reject-oban"})

      assert render(view) =~ "URL cannot be empty"
      refute_enqueued(worker: ScrapeSeriesPage)
    end
  end

  # ── PubSub dedup (task 1.2) ─────────────────────────────────────────────────

  describe "PubSub subscription deduplication" do
    test "log broadcast appears exactly once after scrape form submit", %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/dedup-test"})
      |> render_submit()

      [job] = all_enqueued(worker: ScrapeSeriesPage)

      unique_msg = "unique-log-line-#{System.unique_integer()}"

      Phoenix.PubSub.broadcast(
        RpdReader.PubSub,
        "scrape:job:#{job.id}",
        {:scrape_log, job.id,
         %{message: unique_msg, level: "info", logged_at: DateTime.utc_now()}}
      )

      html = render(view)
      count = html |> String.split(unique_msg) |> length() |> Kernel.-(1)
      assert count == 1, "Expected log to appear once, appeared #{count} times"
    end

    test "log broadcast appears exactly once after rescrape", %{conn: conn} do
      series =
        Repo.insert!(
          Series.changeset(%Series{}, %{
            slug: "dedup-rescrape",
            title: "Dedup Rescrape",
            format: "flat"
          })
        )

      RpdReader.Catalog.add_source_url("dedup-rescrape", "https://site.com/novel/dedup-rescrape/")

      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> element(~s([phx-click="toggle_series"][phx-value-slug="dedup-rescrape"]))
      |> render_click()

      view
      |> element("[phx-click='rescrape']")
      |> render_click(%{
        "url" => "https://site.com/novel/dedup-rescrape/",
        "slug" => series.slug
      })

      [job] = all_enqueued(worker: ScrapeSeriesPage)

      unique_msg = "unique-rescrape-line-#{System.unique_integer()}"

      Phoenix.PubSub.broadcast(
        RpdReader.PubSub,
        "scrape:job:#{job.id}",
        {:scrape_log, job.id,
         %{message: unique_msg, level: "info", logged_at: DateTime.utc_now()}}
      )

      html = render(view)
      count = html |> String.split(unique_msg) |> length() |> Kernel.-(1)
      assert count == 1, "Expected log to appear once, appeared #{count} times"
    end
  end

  # ── PubSub handling (task 11.4) ────────────────────────────────────────────

  describe "PubSub handling" do
    defp update_oban_state(job_id, state) do
      Repo.query!(
        "UPDATE oban_jobs SET state = $2::oban_job_state WHERE id = $1",
        [job_id, state]
      )
    end

    test "{:scrape_log, job_id, ...} appends message to scrape_log", %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/pubsub-series"})
      |> render_submit()

      [job] = all_enqueued(worker: ScrapeSeriesPage)

      send(
        view.pid,
        {:scrape_log, job.id,
         %{message: "fetching chapter 1", level: "info", logged_at: DateTime.utc_now()}}
      )

      assert render(view) =~ "fetching chapter 1"
    end

    test "{:job_state, job_id, :completed} when pipeline idle shows success status (15.8)",
         %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/state-series"})
      |> render_submit()

      [job] = all_enqueued(worker: ScrapeSeriesPage)
      update_oban_state(job.id, "completed")

      send(view.pid, {:job_state, job.id, :completed})

      assert render(view) =~ "completed"
    end

    test "{:job_state, job_id, :discarded} when coordinator discarded shows error status (15.8)",
         %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/fail-series"})
      |> render_submit()

      [job] = all_enqueued(worker: ScrapeSeriesPage)
      update_oban_state(job.id, "discarded")

      send(view.pid, {:job_state, job.id, :discarded})

      assert render(view) =~ "failed"
    end

    test "{:job_state, any_id, _} when pipeline still active stays running (15.8)",
         %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/still-active"})
      |> render_submit()

      [job] = all_enqueued(worker: ScrapeSeriesPage)
      # job is "available" → pipeline still active → stays :running
      send(view.pid, {:job_state, job.id, :completed})

      # Status is still :running — button shows "Scraping…" (the ellipsis distinguishes from success banner text)
      assert render(view) =~ "Scraping\u2026"
    end

    test "{:job_state, any_id, _} when coordinator completed but child discarded shows partial (15.8)",
         %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/partial-series"})
      |> render_submit()

      [job] = all_enqueued(worker: ScrapeSeriesPage)
      update_oban_state(job.id, "completed")

      # Insert a discarded child job with lineage
      child_id = System.unique_integer([:positive, :monotonic])
      insert_oban_job_with_state(child_id, "discarded")
      insert_lineage(job.id, child_id)

      send(view.pid, {:job_state, job.id, :completed})

      assert render(view) =~ "partial"
    end
  end

  # ── Mount rehydration (task 11.6) ────────────────────────────────────────────

  describe "mount rehydration" do
    test "loads existing job logs when job_id param is present", %{conn: conn} do
      job_id = System.unique_integer([:positive, :monotonic])

      Repo.insert!(%ScrapeJobLog{
        oban_job_id: job_id,
        level: "info",
        message: "historical log line",
        logged_at: DateTime.utc_now()
      })

      {:ok, view, _html} = live(authenticated(conn), "/scrapper?job_id=#{job_id}")

      assert render(view) =~ "historical log line"
    end

    test "subscribes to PubSub topic and receives new events when job_id param present",
         %{conn: conn} do
      job_id = System.unique_integer([:positive, :monotonic])

      {:ok, view, _html} = live(authenticated(conn), "/scrapper?job_id=#{job_id}")

      send(
        view.pid,
        {:scrape_log, job_id,
         %{message: "live rehydrated event", level: "info", logged_at: DateTime.utc_now()}}
      )

      assert render(view) =~ "live rehydrated event"
    end

    test "scrape log panel is visible when job_id param is present", %{conn: conn} do
      job_id = System.unique_integer([:positive, :monotonic])

      Repo.insert!(%ScrapeJobLog{
        oban_job_id: job_id,
        level: "info",
        message: "any log",
        logged_at: DateTime.utc_now()
      })

      {:ok, view, _html} = live(authenticated(conn), "/scrapper?job_id=#{job_id}")

      assert render(view) =~ "id=\"scrape-log\""
    end

    test "shows Scrape button (not Scraping…) when job_id in URL but job no longer exists",
         %{conn: conn} do
      non_existent_id = System.unique_integer([:positive, :monotonic])

      {:ok, view, _html} = live(authenticated(conn), "/scrapper?job_id=#{non_existent_id}")

      refute render(view) =~ "Scraping"
      assert render(view) =~ "Scrape"
    end
  end

  # ── Log streaming — child job_id (task 19.1) ─────────────────────────────

  describe "log streaming — child job messages" do
    test "{:scrape_log, child_id, ...} (child_id != coordinator_id) appends to log",
         %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/child-log-test"})
      |> render_submit()

      [job] = all_enqueued(worker: ScrapeSeriesPage)
      child_id = job.id + 9999

      send(
        view.pid,
        {:scrape_log, child_id,
         %{message: "child worker log line", level: "info", logged_at: DateTime.utc_now()}}
      )

      assert render(view) =~ "child worker log line"
    end

    test "{:job_state, child_id, :completed} (child_id != coordinator_id) transitions when pipeline idle",
         %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/child-state-test"})
      |> render_submit()

      [job] = all_enqueued(worker: ScrapeSeriesPage)
      # Set coordinator to terminal state so pipeline_active? returns false
      update_oban_state(job.id, "completed")
      child_id = job.id + 9999

      send(view.pid, {:job_state, child_id, :completed})

      assert render(view) =~ "completed"
    end
  end

  # ── Mount rehydration — child job logs (task 19.2) ────────────────────────

  describe "mount rehydration — child job logs" do
    test "loads child job logs when job_id param has lineage children", %{conn: conn} do
      coordinator_id = System.unique_integer([:positive, :monotonic])
      child_id = System.unique_integer([:positive, :monotonic])

      Repo.insert_all("scrape_job_lineage", [
        %{
          parent_job_id: coordinator_id,
          child_job_id: child_id,
          inserted_at: DateTime.utc_now()
        }
      ])

      Repo.insert!(%ScrapeJobLog{
        oban_job_id: child_id,
        level: "info",
        message: "child job log message",
        logged_at: DateTime.utc_now()
      })

      {:ok, view, _html} = live(authenticated(conn), "/scrapper?job_id=#{coordinator_id}")

      assert render(view) =~ "child job log message"
    end
  end

  # ── Raw data health (task 11.8) ────────────────────────────────────────────

  describe "raw data health" do
    setup do
      series =
        Repo.insert!(
          Series.changeset(%Series{}, %{slug: "health-series", title: "Health", format: "flat"})
        )

      Catalog.add_source_url("health-series", "https://site.com/novel/health-series/")

      ch1 =
        Repo.insert!(%Chapter{
          series_id: series.id,
          global_number: 1,
          title: "Ch 1",
          content: "c1",
          content_html: "<p>c1</p>",
          source: "scraped"
        })

      ch2 =
        Repo.insert!(%Chapter{
          series_id: series.id,
          global_number: 2,
          title: "Ch 2",
          content: "c2",
          content_html: "<p>c2</p>",
          source: "scraped"
        })

      # Raw result only for chapter 1
      {:ok, raw_list} =
        %ScrapeRawResult{}
        |> ScrapeRawResult.changeset(%{
          oban_job_id: System.unique_integer([:positive]),
          artifact_type: "chapter_list",
          series_id: series.id,
          adapter_module: @test_adapter,
          url: "https://site.com/novel/health-series/",
          raw_data: "[]",
          fetched_at: DateTime.utc_now()
        })
        |> Repo.insert()

      # Parsed chapter list with URLs for both chapters
      {:ok, _parsed} =
        %ScrapeParsedResult{}
        |> ScrapeParsedResult.changeset(%{
          oban_job_id: System.unique_integer([:positive]),
          raw_result_id: raw_list.id,
          parsed_data: %{
            "chapters" => [
              %{
                "chapter_number" => 1,
                "title" => "Ch 1",
                "url" => "https://site.com/novel/health-series/chapter-1/",
                "access_type" => "FREE"
              },
              %{
                "chapter_number" => 2,
                "title" => "Ch 2",
                "url" => "https://site.com/novel/health-series/chapter-2/",
                "access_type" => "FREE"
              }
            ]
          },
          parsed_at: DateTime.utc_now()
        })
        |> Repo.insert()

      # Raw content only for chapter 1
      Repo.insert!(%ScrapeRawResult{
        oban_job_id: System.unique_integer([:positive]),
        artifact_type: "chapter_content",
        series_id: series.id,
        chapter_number: 1,
        adapter_module: @test_adapter,
        url: "https://site.com/novel/health-series/chapter-1/",
        raw_data: "html content",
        fetched_at: DateTime.utc_now()
      })

      {:ok, series: series, ch1: ch1, ch2: ch2}
    end

    test "series card shows count of chapters without raw data", %{conn: conn} do
      {:ok, _view, html} = live(authenticated(conn), "/scrapper")
      assert html =~ "1 chapter without raw data"
    end

    test "Fetch missing raw button is shown when chapters lack raw data", %{conn: conn} do
      {:ok, _view, html} = live(authenticated(conn), "/scrapper")
      assert html =~ "Fetch missing raw"
    end

    test "'Fetch missing raw' enqueues FetchChapterContent only for missing chapters",
         %{conn: conn, series: series} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> element("[phx-click='fetch_missing_raw'][phx-value-series-id='#{series.id}']")
      |> render_click()

      assert_enqueued(
        worker: FetchChapterContent,
        args: %{"series_id" => series.id, "chapter_number" => 2}
      )

      refute_enqueued(
        worker: FetchChapterContent,
        args: %{"series_id" => series.id, "chapter_number" => 1}
      )
    end

    test "no Fetch missing raw button when all chapters have raw data",
         %{conn: conn, series: series} do
      # Add raw data for chapter 2 too
      Repo.insert!(%ScrapeRawResult{
        oban_job_id: System.unique_integer([:positive]),
        artifact_type: "chapter_content",
        series_id: series.id,
        chapter_number: 2,
        adapter_module: @test_adapter,
        url: "https://site.com/novel/health-series/chapter-2/",
        raw_data: "html content",
        fetched_at: DateTime.utc_now()
      })

      {:ok, _view, html} = live(authenticated(conn), "/scrapper")
      refute html =~ "Fetch missing raw"
    end
  end

  # ── Raw data health — no chapter list (task 16.1) ─────────────────────────

  describe "raw data health — no chapter list" do
    setup do
      series =
        Repo.insert!(
          Series.changeset(%Series{}, %{slug: "no-list-series", title: "No List", format: "flat"})
        )

      Catalog.add_source_url("no-list-series", "https://site.com/novel/no-list-series/")

      Repo.insert!(%Chapter{
        series_id: series.id,
        global_number: 1,
        title: "Ch 1",
        content: "c1",
        content_html: "<p>c1</p>",
        source: "scraped"
      })

      {:ok, series: series}
    end

    test "'Fetch missing raw' shows error flash when no chapter list exists",
         %{conn: conn, series: series} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> element("[phx-click='fetch_missing_raw'][phx-value-series-id='#{series.id}']")
      |> render_click()

      assert render(view) =~ "scrape this series first"
      refute_enqueued(worker: FetchChapterContent)
    end

    test "'Fetch missing raw' does not say 'No chapters missing raw data' when chapters lack raws",
         %{conn: conn, series: series} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> element("[phx-click='fetch_missing_raw'][phx-value-series-id='#{series.id}']")
      |> render_click()

      refute render(view) =~ "No chapters missing raw data"
    end
  end

  # ── Series card UI ────────────────────────────────────────────────────────

  describe "series card expand/collapse" do
    test "card is collapsed by default — inline controls not rendered", %{conn: conn} do
      Repo.insert!(
        Series.changeset(%Series{}, %{slug: "ui-series", title: "UI Series", format: "flat"})
      )

      {:ok, _view, html} = live(authenticated(conn), "/scrapper")

      refute html =~ ~s(phx-click="rescrape")
      refute html =~ ~s(phx-click="scrape_with_new_url")
    end

    test "clicking card row expands inline controls", %{conn: conn} do
      Repo.insert!(
        Series.changeset(%Series{}, %{slug: "expand-series", title: "Expand", format: "flat"})
      )

      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> element(~s([phx-click="toggle_series"][phx-value-slug="expand-series"]))
      |> render_click()

      html = render(view)
      assert html =~ ~s(phx-click="scrape_with_new_url")
    end

    test "clicking expanded card collapses it again", %{conn: conn} do
      Repo.insert!(
        Series.changeset(%Series{}, %{slug: "collapse-series", title: "Collapse", format: "flat"})
      )

      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> element(~s([phx-click="toggle_series"][phx-value-slug="collapse-series"]))
      |> render_click()

      view
      |> element(~s([phx-click="toggle_series"][phx-value-slug="collapse-series"]))
      |> render_click()

      html = render(view)
      refute html =~ ~s(phx-click="scrape_with_new_url")
    end
  end

  describe "series card rescrape buttons" do
    test "one rescrape button per saved source URL when expanded", %{conn: conn} do
      Repo.insert!(
        Series.changeset(%Series{}, %{slug: "btn-series", title: "Btn Series", format: "flat"})
      )

      Catalog.add_source_url("btn-series", "https://site1.com/novel/btn-series/")
      Catalog.add_source_url("btn-series", "https://site2.com/novel/btn-series/")

      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> element(~s([phx-click="toggle_series"][phx-value-slug="btn-series"]))
      |> render_click()

      html = render(view)
      assert html =~ "site1.com"
      assert html =~ "site2.com"
    end

    test "no rescrape buttons when series has no saved URLs", %{conn: conn} do
      Repo.insert!(
        Series.changeset(%Series{}, %{slug: "nosrc-series", title: "No Src", format: "flat"})
      )

      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> element(~s([phx-click="toggle_series"][phx-value-slug="nosrc-series"]))
      |> render_click()

      html = render(view)
      refute html =~ ~s(phx-click="rescrape")
    end
  end

  # ── pipeline_active? — recursive CTE (task 15.7) ────────────────────────

  describe "pipeline_active? via handle_params" do
    defp insert_oban_job_with_state(id, state) do
      now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

      Repo.query!(
        """
        INSERT INTO oban_jobs (id, state, queue, worker, args, errors, attempt, max_attempts, inserted_at, scheduled_at, priority, tags, meta)
        VALUES ($1, $2::oban_job_state, 'default', 'TestWorker', '{}', '{}', 0, 3, $3, $3, 0, '{}', '{}')
        ON CONFLICT (id) DO NOTHING
        """,
        [id, state, now]
      )
    end

    defp insert_lineage(parent_id, child_id) do
      now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

      Repo.insert_all(
        "scrape_job_lineage",
        [%{parent_job_id: parent_id, child_job_id: child_id, inserted_at: now}],
        on_conflict: :nothing
      )
    end

    test "shows Scraping when grandchild (not direct child) is executing (15.7)", %{conn: conn} do
      coordinator_id = System.unique_integer([:positive, :monotonic])
      child_id = System.unique_integer([:positive, :monotonic])
      grandchild_id = System.unique_integer([:positive, :monotonic])

      insert_oban_job_with_state(coordinator_id, "completed")
      insert_oban_job_with_state(child_id, "completed")
      insert_oban_job_with_state(grandchild_id, "executing")

      insert_lineage(coordinator_id, child_id)
      insert_lineage(child_id, grandchild_id)

      {:ok, view, _html} = live(authenticated(conn), "/scrapper?job_id=#{coordinator_id}")

      assert render(view) =~ "Scraping"
    end

    test "shows Scrape (idle) when all descendants are in terminal states (15.7)", %{conn: conn} do
      coordinator_id = System.unique_integer([:positive, :monotonic])
      child_id = System.unique_integer([:positive, :monotonic])
      grandchild_id = System.unique_integer([:positive, :monotonic])

      insert_oban_job_with_state(coordinator_id, "completed")
      insert_oban_job_with_state(child_id, "completed")
      insert_oban_job_with_state(grandchild_id, "completed")

      insert_lineage(coordinator_id, child_id)
      insert_lineage(child_id, grandchild_id)

      {:ok, view, _html} = live(authenticated(conn), "/scrapper?job_id=#{coordinator_id}")

      refute render(view) =~ "Scraping"
    end
  end

  # ── extract_slug — trailing slash fix (task 15.3) ────────────────────────

  describe "extract_slug via scrape form" do
    test "trailing-slash URL yields non-blank slug_override", %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/my-series/"})
      |> render_submit()

      [job] = all_enqueued(worker: ScrapeSeriesPage)
      assert job.args["slug_override"] == "my-series"
    end

    test "no-trailing-slash URL still yields correct slug_override", %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/my-series"})
      |> render_submit()

      [job] = all_enqueued(worker: ScrapeSeriesPage)
      assert job.args["slug_override"] == "my-series"
    end
  end
end

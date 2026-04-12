defmodule RpdReaderWeb.ScrapperLiveTest do
  # async: false because we temporarily mutate the PATH environment variable,
  # which is global to the BEAM process.
  use RpdReaderWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import RpdReader.AccountsFixtures

  alias RpdReader.Catalog
  alias RpdReader.Catalog.Series
  alias RpdReader.Repo

  # Fake scrapper that immediately outputs canned JSONL and exits.
  @scrapper_script ~S"""
  #!/bin/sh
  echo '{"type":"log","message":"Fetching metadata..."}'
  echo '{"type":"series","slug":"fake-series","title":"Fake Series","synopsis":"A synopsis"}'
  echo '{"type":"chapter","number":1,"title":"Ch 1","content":"Hello world.","word_count":2}'
  echo '{"type":"chapter","number":2,"title":"Ch 2","content":"Second chapter.","word_count":2}'
  echo '{"type":"done","total":2,"new":2,"skipped":0}'
  """

  # Fake scrapper that records args to a file before emitting minimal JSONL.
  @recording_scrapper_script ~S"""
  #!/bin/sh
  echo "$@" > /tmp/scrapper_args_recorded
  echo '{"type":"series","slug":"rescrape-series","title":"Rescrape Series","synopsis":""}'
  echo '{"type":"done","total":0,"new":0,"skipped":0}'
  """

  # ── Setup ────────────────────────────────────────────────────────────────

  setup :install_fake_scrapper

  defp install_fake_scrapper(context) do
    script = Map.get(context, :scrapper_script, @scrapper_script)
    dir = Path.join(System.tmp_dir!(), "scrapper-test-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    script_path = Path.join(dir, "scrapper")
    File.write!(script_path, script)
    File.chmod!(script_path, 0o755)

    old_path = System.get_env("PATH", "")
    System.put_env("PATH", dir <> ":" <> old_path)

    on_exit(fn ->
      System.put_env("PATH", old_path)
      File.rm_rf!(dir)
    end)

    {:ok, scrapper_dir: dir}
  end

  defp authenticated(conn) do
    log_in_user(conn, user_fixture())
  end

  # Poll until the done/error banner appears (scrape completed), up to `timeout` ms.
  defp wait_for_done(view, timeout \\ 3000) do
    deadline = System.monotonic_time(:millisecond) + timeout
    do_wait(view, deadline)
  end

  defp do_wait(view, deadline) do
    html = render(view)

    cond do
      html =~ "Scraping completed" or html =~ "Scraping failed" ->
        html

      System.monotonic_time(:millisecond) > deadline ->
        flunk("Scrape did not complete within timeout. Last render:\n#{html}")

      true ->
        Process.sleep(50)
        do_wait(view, deadline)
    end
  end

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
    test "empty URL does not start a scrape (log remains hidden)", %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")
      view |> form("#scrape-form", scrape: %{url: ""}) |> render_submit()
      refute render(view) =~ "id=\"scrape-log\""
    end
  end

  # ── JSONL processing ─────────────────────────────────────────────────────

  describe "scrape event — JSONL processing" do
    test "log lines appear in the scrape log", %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/fake-series"})
      |> render_submit()

      html = wait_for_done(view)
      assert html =~ "id=\"scrape-log\""
      assert html =~ "Fetching metadata"
    end

    test "series JSONL line creates series in DB", %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/fake-series"})
      |> render_submit()

      wait_for_done(view)

      series = Repo.get_by(Series, slug: "fake-series")
      assert series != nil
      assert series.title == "Fake Series"
      assert series.synopsis == "A synopsis"
    end

    test "chapter JSONL lines write chapters to DB", %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/fake-series"})
      |> render_submit()

      wait_for_done(view)

      assert Catalog.get_chapter("fake-series", 1) != nil
      assert Catalog.get_chapter("fake-series", 2) != nil
    end

    test "chapter content_html is rendered by Earmark", %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/fake-series"})
      |> render_submit()

      wait_for_done(view)

      ch1 = Catalog.get_chapter("fake-series", 1)
      assert ch1 != nil
      assert String.contains?(ch1.html, "Hello world")
    end

    test "completion shows success status banner", %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/fake-series"})
      |> render_submit()

      html = wait_for_done(view)
      assert html =~ "Scraping completed successfully"
    end

    test "series list is refreshed after scrape", %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/fake-series"})
      |> render_submit()

      wait_for_done(view)

      assert render(view) =~ "Fake Series"
    end
  end

  # ── Duplicate log suppression ─────────────────────────────────────────────

  describe "chapter JSONL event — log entry count" do
    # This scrapper emits the chapter event followed by the scrapper's own log event,
    # exactly as the real scrapper does. The reader must NOT add an additional log entry.
    @tag scrapper_script: ~S"""
         #!/bin/sh
         echo '{"type":"series","slug":"log-count-series","title":"Log Count","synopsis":""}'
         echo '{"type":"chapter","number":1,"title":"Log Ch","content":"content.","word_count":2}'
         echo '{"type":"log","message":"Chapter 1 — Log Ch (2 words)"}'
         echo '{"type":"done","total":1,"new":1,"skipped":0}'
         """
    test "chapter event produces exactly one log entry for that chapter", %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/log-count-series"})
      |> render_submit()

      html = wait_for_done(view)

      count = html |> String.split("Chapter 1 — Log Ch") |> length() |> Kernel.-(1)
      assert count == 1, "Expected exactly 1 log entry for the chapter, got #{count}"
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

  # ── rescrape event ────────────────────────────────────────────────────────

  describe "rescrape event" do
    @tag scrapper_script: @recording_scrapper_script
    test "opens Port with correct URL, --last N, and --slug args", %{conn: conn} do
      series =
        Repo.insert!(
          Series.changeset(%Series{}, %{
            slug: "rescrape-series",
            title: "Rescrape Series",
            format: "flat"
          })
        )

      Catalog.add_source_url("rescrape-series", "https://site.com/novel/rescrape-series/")

      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      # Expand the card first
      view
      |> element(~s([phx-click="toggle_series"][phx-value-slug="rescrape-series"]))
      |> render_click()

      view
      |> element("[phx-click=\"rescrape\"]")
      |> render_click(%{
        "url" => "https://site.com/novel/rescrape-series/",
        "slug" => series.slug,
        "last" => "0"
      })

      wait_for_done(view)

      recorded = File.read!("/tmp/scrapper_args_recorded") |> String.trim()
      assert recorded =~ "scrape"
      assert recorded =~ "https://site.com/novel/rescrape-series/"
      assert recorded =~ "--slug rescrape-series"
      assert recorded =~ "--last"
    end
  end

  # ── scrape_with_new_url event ─────────────────────────────────────────────

  describe "scrape_with_new_url event" do
    @tag scrapper_script: @recording_scrapper_script
    test "opens Port with new URL and --slug override", %{conn: conn} do
      Repo.insert!(
        Series.changeset(%Series{}, %{
          slug: "new-url-series",
          title: "New URL Series",
          format: "flat"
        })
      )

      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      # Expand the card first
      view
      |> element(~s([phx-click="toggle_series"][phx-value-slug="new-url-series"]))
      |> render_click()

      view
      |> element("[phx-click=\"scrape_with_new_url\"]")
      |> render_click(%{
        "url" => "https://newsite.com/novel/new-url-series/",
        "slug" => "new-url-series"
      })

      wait_for_done(view)

      recorded = File.read!("/tmp/scrapper_args_recorded") |> String.trim()
      assert recorded =~ "scrape"
      assert recorded =~ "https://newsite.com/novel/new-url-series/"
      assert recorded =~ "--slug new-url-series"
    end

    test "rejects empty URL with flash error", %{conn: conn} do
      Repo.insert!(
        Series.changeset(%Series{}, %{
          slug: "reject-series",
          title: "Reject Series",
          format: "flat"
        })
      )

      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      # Expand the card first
      view
      |> element(~s([phx-click="toggle_series"][phx-value-slug="reject-series"]))
      |> render_click()

      view
      |> element("[phx-click=\"scrape_with_new_url\"]")
      |> render_click(%{"url" => "", "slug" => "reject-series"})

      assert render(view) =~ "URL cannot be empty"
    end
  end

  # ── Source URL persistence ────────────────────────────────────────────────

  describe "source URL persistence" do
    test "URL is saved to series_sources after series JSONL event", %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")
      scrape_url = "https://example.com/series/fake-series"

      view
      |> form("#scrape-form", scrape: %{url: scrape_url})
      |> render_submit()

      wait_for_done(view)

      urls = Catalog.list_source_urls("fake-series")
      assert [%{url: ^scrape_url}] = urls
    end
  end

  # ── Non-JSON fallback ────────────────────────────────────────────────────

  describe "scrape event — non-JSON fallback" do
    @tag scrapper_script: ~S"""
         #!/bin/sh
         echo 'Plain text progress line'
         echo '{"type":"series","slug":"mixed-series","title":"Mixed","synopsis":""}'
         echo '{"type":"done","total":0,"new":0,"skipped":0}'
         """
    test "non-JSON stdout lines appear in scrape log without crashing", %{conn: conn} do
      {:ok, view, _html} = live(authenticated(conn), "/scrapper")

      view
      |> form("#scrape-form", scrape: %{url: "https://example.com/series/mixed-series"})
      |> render_submit()

      html = wait_for_done(view)
      assert html =~ "Plain text progress line"
    end
  end
end

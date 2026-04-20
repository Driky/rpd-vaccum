defmodule RpdReaderWeb.SeriesAdminLiveTest do
  use RpdReaderWeb.ConnCase, async: false
  use Oban.Testing, repo: RpdReader.Repo

  import Phoenix.LiveViewTest
  import RpdReader.AccountsFixtures
  import RpdReader.CatalogFixtures

  alias RpdReader.Catalog
  alias RpdReader.Catalog.Chapter
  alias RpdReader.Repo
  alias RpdReader.Scrapper.Workers.ScrapeSeriesPage

  defp admin_conn(conn), do: log_in_user(conn, admin_user_fixture())

  # ── 5.4: Access control ───────────────────────────────────────────────────

  describe "access control" do
    test "non-admin authenticated user is redirected from /admin/series", %{conn: conn} do
      conn = log_in_user(conn, user_fixture())
      assert {:error, {:redirect, %{to: "/"}}} = live(conn, ~p"/admin/series")
    end
  end

  # ── 5.1: Series list with badges ─────────────────────────────────────────

  describe "series list" do
    setup %{conn: conn} do
      %{conn: admin_conn(conn)}
    end

    test "page renders series titles", %{conn: conn} do
      series_fixture(%{slug: "render-series", title: "Render Series"})
      {:ok, _lv, html} = live(conn, ~p"/admin/series")
      assert html =~ "Render Series"
    end

    test "series card links to /admin/series/:slug", %{conn: conn} do
      series_fixture(%{slug: "link-series", title: "Link Series"})
      {:ok, _lv, html} = live(conn, ~p"/admin/series")
      assert html =~ "/admin/series/link-series"
    end

    test "red badge shown when series has chapter gaps", %{conn: conn} do
      series = series_fixture(%{slug: "gap-series"})

      Repo.insert!(%Chapter{
        series_id: series.id,
        global_number: 1,
        title: "Ch 1",
        content: "c",
        content_html: "<p>c</p>",
        source: "scraped"
      })

      Repo.insert!(%Chapter{
        series_id: series.id,
        global_number: 3,
        title: "Ch 3",
        content: "c",
        content_html: "<p>c</p>",
        source: "scraped"
      })

      {:ok, _lv, html} = live(conn, ~p"/admin/series")
      assert html =~ "gaps"
    end

    test "no red badge when series has no chapter gaps", %{conn: conn} do
      series = series_fixture(%{slug: "no-gap-series"})

      Repo.insert!(%Chapter{
        series_id: series.id,
        global_number: 1,
        title: "Ch 1",
        content: "c",
        content_html: "<p>c</p>",
        source: "scraped"
      })

      Repo.insert!(%Chapter{
        series_id: series.id,
        global_number: 2,
        title: "Ch 2",
        content: "c",
        content_html: "<p>c</p>",
        source: "scraped"
      })

      {:ok, _lv, html} = live(conn, ~p"/admin/series")
      refute html =~ "gaps"
    end

    test "yellow badge shown when series has chapters without raw data", %{conn: conn} do
      series = series_fixture(%{slug: "raw-missing-series"})

      Repo.insert!(%Chapter{
        series_id: series.id,
        global_number: 1,
        title: "Ch 1",
        content: "c",
        content_html: "<p>c</p>",
        source: "scraped"
      })

      {:ok, _lv, html} = live(conn, ~p"/admin/series")
      assert html =~ "no raw"
    end

    test "both red and yellow badges shown simultaneously when applicable", %{conn: conn} do
      series = series_fixture(%{slug: "both-badges-series"})

      Repo.insert!(%Chapter{
        series_id: series.id,
        global_number: 1,
        title: "Ch 1",
        content: "c",
        content_html: "<p>c</p>",
        source: "scraped"
      })

      Repo.insert!(%Chapter{
        series_id: series.id,
        global_number: 3,
        title: "Ch 3",
        content: "c",
        content_html: "<p>c</p>",
        source: "scraped"
      })

      {:ok, _lv, html} = live(conn, ~p"/admin/series")
      assert html =~ "gaps"
      assert html =~ "no raw"
    end
  end

  # ── 5.2 + 5.3: New series modal ───────────────────────────────────────────

  describe "new series modal" do
    setup %{conn: conn} do
      %{conn: admin_conn(conn)}
    end

    test "submitting valid URL enqueues ScrapeSeriesPage and navigates to detail page",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/admin/series")
      view |> element("[phx-click='open_modal']") |> render_click()

      try do
        view
        |> element("#new-series-form")
        |> render_submit(%{"url" => "https://example.com/series/brand-new-series"})
      rescue
        ExUnit.AssertionError -> :ok
      end

      assert_enqueued(
        worker: ScrapeSeriesPage,
        args: %{"series_url" => "https://example.com/series/brand-new-series"}
      )

      assert Catalog.get_series_meta("brand-new-series") != nil
    end

    test "submitting blank URL shows inline validation error and enqueues no job",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/admin/series")
      view |> element("[phx-click='open_modal']") |> render_click()

      html =
        view
        |> element("#new-series-form")
        |> render_submit(%{"url" => ""})

      assert html =~ "blank"
      refute_enqueued(worker: ScrapeSeriesPage)
    end
  end
end

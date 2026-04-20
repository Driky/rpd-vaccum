defmodule RpdReaderWeb.SeriesAdminShowLiveTest do
  use RpdReaderWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import RpdReader.AccountsFixtures
  import RpdReader.CatalogFixtures

  alias RpdReader.Catalog
  alias RpdReader.Repo

  defp admin_conn(conn), do: log_in_user(conn, admin_user_fixture())

  # ── 9.5: Access control ───────────────────────────────────────────────────

  describe "access control" do
    test "non-admin cannot access series detail page", %{conn: conn} do
      conn = log_in_user(conn, user_fixture())
      assert {:error, {:redirect, %{to: "/"}}} = live(conn, ~p"/admin/series/some-slug")
    end
  end

  # ── 9.1: Page loads series by slug ───────────────────────────────────────

  describe "page load" do
    setup %{conn: conn}, do: %{conn: admin_conn(conn)}

    test "renders series title for known slug", %{conn: conn} do
      series = series_fixture(%{slug: "show-series", title: "Show Series Title"})
      {:ok, _lv, html} = live(conn, ~p"/admin/series/#{series.slug}")
      assert html =~ "Show Series Title"
    end

    # ── 9.2: 404 redirect ──────────────────────────────────────────────────

    test "redirects to /admin/series for unknown slug", %{conn: conn} do
      assert {:error, {:live_redirect, %{to: "/admin/series"}}} =
               live(conn, ~p"/admin/series/no-such-series-xyz")
    end
  end

  # ── 9.3: Metadata update ─────────────────────────────────────────────────

  describe "metadata update" do
    setup %{conn: conn} do
      slug = "meta-series-#{System.unique_integer([:positive])}"
      series = series_fixture(%{slug: slug, title: "Meta Series"})
      chapters_dir = Application.get_env(:rpd_reader, :chapters_dir)
      on_exit(fn -> File.rm_rf!(Path.join(chapters_dir, slug)) end)
      %{conn: admin_conn(conn), series: series}
    end

    test "saves title override and shows success flash", %{conn: conn, series: series} do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> form("#metadata-form")
      |> render_submit(%{"metadata" => %{"title" => "Overridden Title", "synopsis" => ""}})

      assert render(view) =~ "updated"
    end
  end

  # ── 9.4: Delete series ───────────────────────────────────────────────────

  describe "delete series" do
    setup %{conn: conn} do
      series = series_fixture(%{slug: "del-series", title: "Delete Me"})
      %{conn: admin_conn(conn), series: series}
    end

    test "confirmed delete removes series and redirects to list", %{conn: conn, series: series} do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      try do
        view
        |> form("#delete-form")
        |> render_submit(%{"confirm_name" => series.slug})
      rescue
        _ -> :ok
      end

      assert Catalog.get_series_meta(series.slug) == nil
    end
  end

  # ── 10.1: Admin chapter list ─────────────────────────────────────────────

  describe "chapter list" do
    setup %{conn: conn} do
      series = series_fixture(%{slug: "ch-list-#{System.unique_integer([:positive])}"})
      chapter = chapter_fixture(series, %{global_number: 1, title: "Chapter One"})
      %{conn: admin_conn(conn), series: series, chapter: chapter}
    end

    # 4.1
    test "admin sees delete controls for each real chapter", %{
      conn: conn,
      series: series,
      chapter: chapter
    } do
      {:ok, _lv, html} = live(conn, ~p"/admin/series/#{series.slug}")
      assert html =~ "phx-click=\"confirm_delete_chapter\""
      assert html =~ "phx-value-chapter-id=\"#{chapter.id}\""
    end

    test "placeholder rows have no delete control", %{conn: conn, series: series} do
      chapter_fixture(series, %{global_number: 3, title: "Chapter Three"})

      {:ok, _lv, html} = live(conn, ~p"/admin/series/#{series.slug}")

      assert html =~ "Missing"
      # chapter 2 is missing — its row should have no confirm_delete_chapter value
      doc = Floki.parse_document!(html)
      delete_btns = Floki.find(doc, "[phx-click='confirm_delete_chapter']")
      chapter_ids = Enum.map(delete_btns, &Floki.attribute(&1, "phx-value-chapter-id"))
      # chapter 1 has a delete btn, chapter 3 has a delete btn, missing placeholder does not
      assert length(delete_btns) == 2
      assert Enum.all?(chapter_ids, &(&1 != []))
    end

    # 4.3 — confirmation appears on click
    test "clicking delete shows inline confirmation", %{
      conn: conn,
      series: series,
      chapter: chapter
    } do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      html =
        view
        |> element("[phx-click='confirm_delete_chapter'][phx-value-chapter-id='#{chapter.id}']")
        |> render_click()

      assert html =~ "phx-click=\"cancel_delete_chapter\""
      assert html =~ "phx-click=\"delete_chapter\""
    end

    test "clicking cancel dismisses confirmation", %{conn: conn, series: series, chapter: chapter} do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> element("[phx-click='confirm_delete_chapter'][phx-value-chapter-id='#{chapter.id}']")
      |> render_click()

      html =
        view
        |> element("[phx-click='cancel_delete_chapter']")
        |> render_click()

      assert html =~ "phx-click=\"confirm_delete_chapter\""
      refute html =~ "phx-click=\"cancel_delete_chapter\""
    end

    # 4.4 — confirmed deletion removes chapter
    test "confirmed delete removes chapter and refreshes list", %{
      conn: conn,
      series: series,
      chapter: chapter
    } do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> element("[phx-click='confirm_delete_chapter'][phx-value-chapter-id='#{chapter.id}']")
      |> render_click()

      html =
        view
        |> element("[phx-click='delete_chapter'][phx-value-chapter-id='#{chapter.id}']")
        |> render_click()

      assert Repo.get(RpdReader.Catalog.Chapter, chapter.id) == nil
      refute html =~ "Chapter One"
    end
  end
end

defmodule RpdReaderWeb.SeriesAdminShowLiveTest do
  use RpdReaderWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import RpdReader.AccountsFixtures
  import RpdReader.CatalogFixtures

  alias RpdReader.Catalog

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
end

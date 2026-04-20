defmodule RpdReaderWeb.AdminRoutingTest do
  use RpdReaderWeb.ConnCase

  import Phoenix.LiveViewTest
  import RpdReader.AccountsFixtures
  import RpdReader.CatalogFixtures

  # ── 4.1 — /scrapper requires admin ───────────────────────────────────────

  describe "access control — /scrapper" do
    test "non-admin authenticated user is redirected from /scrapper", %{conn: conn} do
      conn = log_in_user(conn, user_fixture())
      assert {:error, {:redirect, %{to: "/"}}} = live(conn, ~p"/scrapper")
    end
  end

  # ── 4.2 — /jobs requires admin ───────────────────────────────────────────

  describe "access control — /jobs" do
    test "non-admin authenticated user is redirected from /jobs", %{conn: conn} do
      conn = log_in_user(conn, user_fixture())
      assert {:error, {:redirect, %{to: "/"}}} = live(conn, ~p"/jobs")
    end
  end

  # ── 4.3 + 4.4 — /admin/series shell ─────────────────────────────────────

  describe "/admin/series shell" do
    setup %{conn: conn} do
      %{conn: log_in_user(conn, admin_user_fixture())}
    end

    test "admin user can access /admin/series", %{conn: conn} do
      {:ok, _lv, html} = live(conn, ~p"/admin/series")
      assert html =~ "Series Admin"
    end

    test "admin user can access /admin/series/:slug for known series", %{conn: conn} do
      series = series_fixture(%{slug: "routing-test-series", title: "Routing Test Series"})
      {:ok, _lv, html} = live(conn, ~p"/admin/series/#{series.slug}")
      assert html =~ "Routing Test Series"
    end
  end
end

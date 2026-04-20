defmodule RpdReaderWeb.AdminRoutingTest do
  use RpdReaderWeb.ConnCase

  import Phoenix.LiveViewTest
  import RpdReader.AccountsFixtures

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

    test "admin user can access /admin/series/:slug", %{conn: conn} do
      {:ok, _lv, html} = live(conn, ~p"/admin/series/some-series")
      assert html =~ "some-series"
    end
  end

  # ── 4.5 — /series-management redirects ───────────────────────────────────

  describe "legacy URL redirects" do
    test "/series-management redirects to /admin/series for admin user", %{conn: conn} do
      conn = log_in_user(conn, admin_user_fixture())

      assert {:error, {:live_redirect, %{to: "/admin/series"}}} =
               live(conn, ~p"/series-management")
    end
  end
end

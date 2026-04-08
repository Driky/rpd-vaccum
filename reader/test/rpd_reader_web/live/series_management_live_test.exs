defmodule RpdReaderWeb.SeriesManagementLiveTest do
  use RpdReaderWeb.ConnCase

  import Phoenix.LiveViewTest
  import RpdReader.AccountsFixtures

  describe "access control" do
    test "admin user can access /series-management", %{conn: conn} do
      admin = admin_user_fixture()
      conn = log_in_user(conn, admin)

      {:ok, lv, html} = live(conn, ~p"/series-management")
      assert html =~ "Series Management"
      # Stop the LiveView so it releases its DB connection before the next test
      :ok = GenServer.stop(lv.pid, :normal, 1_000)
    end

    test "non-admin authenticated user is redirected from /series-management", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)

      assert {:error, {:redirect, %{to: "/"}}} = live(conn, ~p"/series-management")
    end
  end
end

defmodule RpdReaderWeb.SeriesManagementLiveTest do
  use RpdReaderWeb.ConnCase

  import Phoenix.LiveViewTest
  import RpdReader.AccountsFixtures

  # The /series-management route now redirects to /admin/series.
  # Functionality tests will be restored at /admin/series in the next change.

  describe "access control" do
    test "non-admin authenticated user is redirected from /series-management", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)

      assert {:error, {:redirect, %{to: "/"}}} = live(conn, ~p"/series-management")
    end
  end
end

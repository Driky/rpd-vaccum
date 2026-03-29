defmodule RpdReaderWeb.PageControllerTest do
  use RpdReaderWeb.ConnCase

  test "GET / redirects to setup when no users exist", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert redirected_to(conn) == ~p"/setup"
  end

  test "GET / redirects to login when users exist but not authenticated", %{conn: conn} do
    RpdReader.AccountsFixtures.user_fixture()
    conn = get(conn, ~p"/")
    assert redirected_to(conn) == ~p"/users/log-in"
  end
end

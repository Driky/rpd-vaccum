defmodule RpdReaderWeb.PageControllerTest do
  use RpdReaderWeb.ConnCase

  test "GET / renders series list", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert html_response(conn, 200) =~ "RPD Reader"
  end
end

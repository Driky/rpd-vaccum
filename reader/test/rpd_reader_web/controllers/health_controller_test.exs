defmodule RpdReaderWeb.HealthControllerTest do
  use RpdReaderWeb.ConnCase, async: true

  describe "GET /health" do
    test "answers ok without a login, even before the first user exists", %{conn: conn} do
      conn = get(conn, "/health")

      assert json_response(conn, 200) == %{"status" => "ok"}
    end

    test "answers whatever format the client accepts, as curl asks for */*", %{conn: conn} do
      conn = conn |> put_req_header("accept", "*/*") |> get("/health")

      assert json_response(conn, 200) == %{"status" => "ok"}
    end
  end
end

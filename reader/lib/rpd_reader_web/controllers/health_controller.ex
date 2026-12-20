defmodule RpdReaderWeb.HealthController do
  @moduledoc """
  Says that the app serves requests, for Coolify's health check and the deploy.

  It does not query the database: the migrations that run before the server
  starts already need it, and restarting Postgres must not take the app out of
  service.
  """

  use RpdReaderWeb, :controller

  @doc "Answer 200 to anyone."
  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, _params), do: json(conn, %{status: "ok"})
end

defmodule RpdReaderWeb.Plugs.RequireBootstrap do
  @moduledoc """
  Redirects every request to /setup when no users exist yet,
  except for /setup itself (so SetupLive can render).
  """

  import Plug.Conn
  import Phoenix.Controller

  alias RpdReader.Accounts
  use RpdReaderWeb, :verified_routes

  @spec init(keyword()) :: keyword()
  def init(opts), do: opts

  @spec call(Plug.Conn.t(), keyword()) :: Plug.Conn.t()
  def call(conn, _opts) do
    cond do
      conn.request_path == "/setup" ->
        conn

      Accounts.user_count() == 0 ->
        conn
        |> redirect(to: ~p"/setup")
        |> halt()

      true ->
        conn
    end
  end
end

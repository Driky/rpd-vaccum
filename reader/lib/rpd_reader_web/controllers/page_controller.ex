defmodule RpdReaderWeb.PageController do
  use RpdReaderWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end

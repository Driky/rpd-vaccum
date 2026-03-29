defmodule RpdReaderWeb.Router do
  use RpdReaderWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {RpdReaderWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  scope "/", RpdReaderWeb do
    pipe_through :browser

    live "/", SeriesLive, :index
    live "/:series", SeriesLive, :show
    live "/:series/:chapter", ChapterLive, :show
  end
end

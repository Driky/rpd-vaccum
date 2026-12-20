defmodule RpdReaderWeb.Router do
  use RpdReaderWeb, :router

  import RpdReaderWeb.UserAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {RpdReaderWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_scope_for_user
    plug RpdReaderWeb.Plugs.RequireBootstrap
  end

  # ── Health check (no pipeline: no session, no login, no /setup redirect) ────
  scope "/", RpdReaderWeb do
    get "/health", HealthController, :show
  end

  # ── Bootstrap (no auth, no redirect_if_authenticated) ──────────────────────
  scope "/", RpdReaderWeb do
    pipe_through :browser

    live "/setup", SetupLive, :index
  end

  # ── Session routes (accessible to all) ──────────────────────────────────────
  scope "/", RpdReaderWeb do
    pipe_through :browser

    get "/users/log-in", UserSessionController, :new
    post "/users/log-in", UserSessionController, :create
    delete "/users/log-out", UserSessionController, :delete
    get "/users/passkey-callback", UserSessionController, :passkey_callback
    get "/users/register-callback", UserSessionController, :register_callback

    # Passkey live route must come before the :token wildcard below
    live_session :passkey_login do
      live "/users/log-in/passkey", PasskeyLoginLive, :new
    end

    live_session :register,
      on_mount: [{RpdReaderWeb.UserAuth, :fetch_current_scope_for_user}] do
      live "/register", RegisterLive, :index
    end

    # Wildcard — must be last among /users/log-in/* routes
    get "/users/log-in/:token", UserSessionController, :confirm
  end

  # ── Protected controller routes (must be before live wildcard routes) ───────
  scope "/users", RpdReaderWeb do
    pipe_through [:browser, :require_authenticated_user]

    get "/settings", UserSettingsController, :edit
    put "/settings", UserSettingsController, :update
    get "/settings/confirm-email/:token", UserSettingsController, :confirm_email
  end

  # ── Protected live routes — require login ────────────────────────────────────────
  scope "/", RpdReaderWeb do
    pipe_through [:browser, :require_authenticated_user]

    get "/covers/:series", CoverController, :show
    get "/oauth/gdrive/callback", OAuthController, :gdrive_callback

    live_session :require_authenticated_user,
      on_mount: [{RpdReaderWeb.UserAuth, :require_authenticated_user}] do
      live "/", SeriesIndexLive, :index
      live "/serie/:series", SeriesShowLive, :show
      live "/serie/:series/:chapter", ChapterLive, :show
      live "/serie/:series/volume/:vol/chapter/:ch", ChapterLive, :show
      live "/settings", SettingsLive, :index
    end

    live_session :require_admin_user,
      on_mount: [{RpdReaderWeb.UserAuth, :require_admin_user}] do
      live "/scrapper", ScrapperLive, :index
      live "/jobs", JobsLive, :index
      live "/jobs/:id", JobsLive, :show
      live "/invite-codes", InviteCodesLive, :index
      live "/admin/series", SeriesAdminLive, :index
      live "/admin/series/:slug", SeriesAdminShowLive, :show
      live "/admin/series/:slug/import", PdfImportLive, :import
    end
  end
end

defmodule RpdReaderWeb.OAuthController do
  @moduledoc "Handles OAuth 2.0 callback routes."

  use RpdReaderWeb, :controller

  alias RpdReader.GoogleAuth

  @doc false
  def gdrive_callback(conn, %{"code" => code}) do
    redirect_uri = gdrive_redirect_uri()

    case GoogleAuth.exchange_code(code, redirect_uri) do
      {:ok, refresh_token} ->
        GoogleAuth.store_refresh_token(refresh_token)

        conn
        |> put_flash(:info, "Google Drive connected.")
        |> redirect(to: ~p"/settings")

      {:error, reason} ->
        conn
        |> put_flash(:error, "Could not connect Google Drive: #{reason}")
        |> redirect(to: ~p"/settings")
    end
  end

  def gdrive_callback(conn, %{"error" => _reason}) do
    conn
    |> put_flash(:error, "Google Drive authorization was denied.")
    |> redirect(to: ~p"/settings")
  end

  # ── Private ────────────────────────────────────────────────────────────────

  defp gdrive_redirect_uri do
    RpdReaderWeb.Endpoint.url() <> "/oauth/gdrive/callback"
  end
end

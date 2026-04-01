defmodule RpdReader.GoogleAuth do
  @moduledoc """
  Google OAuth 2.0 helpers for the Authorization Code flow.

  Builds the authorization URL, exchanges the code for tokens, and refreshes
  access tokens using the stored refresh token. All functions are pure or read/write
  `AppSettings` — no GenServer.

  Configuration is read from the `:backup` application env key:
  - `:gdrive_oauth_client_id`
  - `:gdrive_oauth_client_secret`
  """

  alias RpdReader.AppSettings

  @auth_url "https://accounts.google.com/o/oauth2/v2/auth"
  @token_url "https://oauth2.googleapis.com/token"
  @scope "https://www.googleapis.com/auth/drive.file"
  @settings_key "gdrive_refresh_token"

  @doc """
  Builds the Google OAuth 2.0 authorization URL to redirect the user to.

  `redirect_uri` must match one of the authorized redirect URIs configured in
  Google Cloud Console.
  """
  @spec authorization_url(String.t()) :: String.t()
  def authorization_url(redirect_uri) do
    %{client_id: client_id} = credentials()

    params =
      URI.encode_query(%{
        "client_id" => client_id,
        "redirect_uri" => redirect_uri,
        "response_type" => "code",
        "scope" => @scope,
        "access_type" => "offline",
        "prompt" => "consent"
      })

    "#{@auth_url}?#{params}"
  end

  @doc """
  Exchanges an authorization `code` for a refresh token.

  Returns `{:ok, refresh_token}` on success, `{:error, reason}` on failure.
  """
  @spec exchange_code(String.t(), String.t()) :: {:ok, String.t()} | {:error, String.t()}
  def exchange_code(code, redirect_uri) do
    %{client_id: client_id, client_secret: client_secret} = credentials()

    case Req.post(@token_url,
           form: [
             code: code,
             client_id: client_id,
             client_secret: client_secret,
             redirect_uri: redirect_uri,
             grant_type: "authorization_code"
           ]
         ) do
      {:ok, %{status: 200, body: %{"refresh_token" => refresh_token}}} ->
        {:ok, refresh_token}

      {:ok, %{status: status, body: body}} ->
        {:error, "Token exchange failed (#{status}): #{inspect(body)}"}

      {:error, reason} ->
        {:error, "HTTP error: #{inspect(reason)}"}
    end
  end

  @doc """
  Fetches a fresh access token using the stored refresh token.

  Returns `{:ok, access_token}` or `{:error, reason}`.
  """
  @spec get_access_token() :: {:ok, String.t()} | {:error, String.t()}
  def get_access_token do
    case AppSettings.get(@settings_key) do
      nil ->
        {:error, "Google Drive not connected — no refresh token stored"}

      refresh_token ->
        %{client_id: client_id, client_secret: client_secret} = credentials()

        case Req.post(@token_url,
               form: [
                 refresh_token: refresh_token,
                 client_id: client_id,
                 client_secret: client_secret,
                 grant_type: "refresh_token"
               ]
             ) do
          {:ok, %{status: 200, body: %{"access_token" => access_token}}} ->
            {:ok, access_token}

          {:ok, %{status: status, body: body}} ->
            {:error, "Token refresh failed (#{status}): #{inspect(body)}"}

          {:error, reason} ->
            {:error, "HTTP error: #{inspect(reason)}"}
        end
    end
  end

  @doc "Persists the refresh token in `AppSettings`."
  @spec store_refresh_token(String.t()) :: :ok
  def store_refresh_token(token), do: AppSettings.put(@settings_key, token)

  @doc "Removes the refresh token from `AppSettings`."
  @spec clear_refresh_token() :: :ok
  def clear_refresh_token, do: AppSettings.delete(@settings_key)

  @doc "Returns `true` if a refresh token is stored, `false` otherwise."
  @spec connected?() :: boolean()
  def connected?, do: AppSettings.get(@settings_key) != nil

  # ── Private ────────────────────────────────────────────────────────────────

  defp credentials do
    config = Application.get_env(:rpd_reader, :backup, [])

    %{
      client_id: Keyword.get(config, :gdrive_oauth_client_id),
      client_secret: Keyword.get(config, :gdrive_oauth_client_secret)
    }
  end
end

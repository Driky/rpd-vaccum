defmodule RpdReaderWeb.PasskeyLoginLive do
  @moduledoc """
  Handles WebAuthn passkey authentication.

  ## Flow
  1. On mount (after socket connect), generates an authentication challenge
     and pushes `"passkey_auth_challenge"` to the client.
  2. The `PasskeyAuth` JS hook calls `navigator.credentials.get()` and pushes
     `"passkey_auth_complete"` with the credential back to the server.
  3. Server validates via `Accounts.authenticate_passkey/5`. On success, a
     short-lived `Phoenix.Token` is signed and the client is redirected to
     `GET /users/passkey-callback?token=...` which creates the session.
  """

  use RpdReaderWeb, :live_view

  alias RpdReader.Accounts

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    if connected?(socket) do
      challenge = Accounts.new_authentication_challenge()

      socket =
        socket
        |> assign(:challenge, challenge)
        |> push_event("passkey_auth_challenge", %{
          challenge: Base.encode64(challenge.bytes, padding: false),
          rp_id: challenge.rp_id,
          timeout: 60_000
        })

      {:ok, socket}
    else
      {:ok, assign(socket, :challenge, nil)}
    end
  end

  @impl Phoenix.LiveView
  def handle_event(
        "passkey_auth_complete",
        %{
          "credential_id" => credential_id_b64,
          "auth_data" => auth_data_b64,
          "sig" => sig_b64,
          "client_data_json" => client_data_json_b64
        },
        socket
      ) do
    challenge = socket.assigns.challenge

    if challenge == nil do
      {:noreply, put_flash(socket, :error, "No pending challenge. Please try again.")}
    else
      credential_id = Base.decode64!(credential_id_b64, padding: false)
      auth_data = Base.decode64!(auth_data_b64, padding: false)
      sig = Base.decode64!(sig_b64, padding: false)
      client_data_json = Base.decode64!(client_data_json_b64, padding: false)

      case Accounts.authenticate_passkey(
             credential_id,
             auth_data,
             sig,
             client_data_json,
             challenge
           ) do
        {:ok, user} ->
          token =
            Phoenix.Token.sign(
              RpdReaderWeb.Endpoint,
              "passkey_login",
              user.id
            )

          {:noreply, redirect(socket, to: "/users/passkey-callback?token=#{token}")}

        {:error, _reason} ->
          {:noreply,
           socket
           |> assign(:challenge, nil)
           |> put_flash(:error, "Passkey authentication failed. Please try again.")}
      end
    end
  end

  def handle_event("passkey_auth_error", %{"reason" => reason}, socket) do
    {:noreply,
     socket
     |> assign(:challenge, nil)
     |> put_flash(:error, "Passkey authentication failed: #{reason}")}
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div
      id="passkey-login"
      phx-hook="PasskeyAuth"
      class="min-h-screen flex items-center justify-center"
      style="background-color: var(--reader-bg)"
    >
      <div class="text-center space-y-4">
        <p class="text-lg" style="color: var(--reader-fg)">Waiting for passkey…</p>
        <p class="text-sm" style="color: var(--reader-fg-muted)">
          Your browser should prompt you to authenticate.
        </p>
        <.link
          navigate={~p"/users/log-in"}
          class="text-sm hover:underline block"
          style="color: var(--reader-accent)"
        >
          ← Back to login
        </.link>
      </div>
    </div>
    """
  end
end

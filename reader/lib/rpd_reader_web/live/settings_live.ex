defmodule RpdReaderWeb.SettingsLive do
  @moduledoc """
  User settings page — currently supports passkey management.

  ## Passkey registration flow
  1. User clicks "Add passkey"
  2. Server generates a Wax challenge and pushes it to the client via `"passkey_challenge"` event
  3. The `PasskeyRegistration` JS hook calls `navigator.credentials.create()` with the challenge
  4. The JS hook pushes `"passkey_register_complete"` with the attestation back to the server
  5. Server validates via `Accounts.register_passkey/5` and refreshes the passkey list
  """

  use RpdReaderWeb, :live_view

  alias RpdReader.Accounts

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    user = socket.assigns.current_scope.user
    passkeys = Accounts.list_passkeys(user)
    {:ok, assign(socket, passkeys: passkeys, page_title: "Settings", challenge: nil)}
  end

  @impl Phoenix.LiveView
  def handle_event("request_passkey_challenge", _params, socket) do
    user = socket.assigns.current_scope.user
    challenge = Accounts.new_passkey_challenge(user)

    socket =
      socket
      |> assign(:challenge, challenge)
      |> push_event("passkey_challenge", format_challenge(challenge, user))

    {:noreply, socket}
  end

  def handle_event(
        "passkey_register_complete",
        %{
          "attestation_object" => attestation_b64,
          "client_data_json" => client_data_b64,
          "label" => label
        },
        socket
      ) do
    user = socket.assigns.current_scope.user
    challenge = socket.assigns.challenge

    if challenge == nil do
      {:noreply, put_flash(socket, :error, "No pending challenge. Please try again.")}
    else
      attestation = Base.decode64!(attestation_b64, padding: false)
      client_data = Base.decode64!(client_data_b64, padding: false)

      case Accounts.register_passkey(user, attestation, client_data, challenge, label) do
        {:ok, _passkey} ->
          passkeys = Accounts.list_passkeys(user)

          {:noreply,
           socket
           |> assign(passkeys: passkeys, challenge: nil)
           |> put_flash(:info, "Passkey registered successfully.")}

        {:error, reason} ->
          {:noreply,
           socket
           |> assign(:challenge, nil)
           |> put_flash(:error, "Passkey registration failed: #{inspect(reason)}")}
      end
    end
  end

  def handle_event("passkey_register_error", %{"reason" => reason}, socket) do
    {:noreply,
     socket
     |> assign(:challenge, nil)
     |> put_flash(:error, "Passkey registration failed: #{reason}")}
  end

  def handle_event("delete_passkey", %{"id" => id}, socket) do
    user = socket.assigns.current_scope.user
    Accounts.delete_passkey(user, String.to_integer(id))
    passkeys = Accounts.list_passkeys(user)
    {:noreply, assign(socket, :passkeys, passkeys)}
  end

  # ── Helpers ────────────────────────────────────────────────────────────────

  defp format_challenge(challenge, user) do
    %{
      challenge: Base.encode64(challenge.bytes, padding: false),
      rp: %{
        id: challenge.rp_id,
        name: "RPD Reader"
      },
      user: %{
        id: Base.encode64(Integer.to_string(user.id), padding: false),
        name: user.email,
        displayName: user.email
      },
      timeout: 60_000,
      attestation: "none",
      pubKeyCredParams: [%{type: "public-key", alg: -7}, %{type: "public-key", alg: -257}]
    }
  end

  # ── Render ─────────────────────────────────────────────────────────────────

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div
      id="passkey-registration"
      class="min-h-screen"
      style="background-color: var(--reader-bg)"
      phx-hook="PasskeyRegistration"
    >
      <div class="max-w-2xl mx-auto px-4 py-12">
        <div class="flex items-center justify-between mb-8">
          <div>
            <.link
              navigate={~p"/"}
              class="text-sm hover:underline block mb-2"
              style="color: var(--reader-accent)"
            >
              ← Back
            </.link>
            <h1 class="text-3xl font-bold" style="color: var(--reader-fg)">Settings</h1>
          </div>
          <.link
            href={~p"/users/log-out"}
            method="delete"
            class="text-sm hover:underline"
            style="color: var(--reader-fg-muted)"
          >
            Log out
          </.link>
        </div>

        <%!-- Passkeys section --%>
        <div
          class="rounded-xl p-6 mb-6"
          style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
        >
          <div class="flex items-center justify-between mb-4">
            <h2 class="text-lg font-semibold" style="color: var(--reader-fg)">Passkeys</h2>
            <button
              phx-click="request_passkey_challenge"
              class="px-4 py-2 rounded-lg text-sm font-medium transition-opacity hover:opacity-80"
              style="background-color: var(--reader-accent); color: #fff"
            >
              + Add passkey
            </button>
          </div>

          <%= if @passkeys == [] do %>
            <p class="text-sm" style="color: var(--reader-fg-muted)">
              No passkeys registered yet. Add one to log in without a password.
            </p>
          <% else %>
            <div class="divide-y" style="border-color: var(--reader-border)">
              <%= for pk <- @passkeys do %>
                <div class="flex items-center justify-between py-3">
                  <div>
                    <p class="text-sm font-medium" style="color: var(--reader-fg)">{pk.label}</p>
                    <p class="text-xs" style="color: var(--reader-fg-muted)">
                      Added {Calendar.strftime(pk.inserted_at, "%b %d, %Y")}
                    </p>
                  </div>
                  <button
                    phx-click="delete_passkey"
                    phx-value-id={pk.id}
                    class="text-sm hover:underline"
                    style="color: var(--reader-fg-muted)"
                    data-confirm="Remove this passkey?"
                  >
                    Remove
                  </button>
                </div>
              <% end %>
            </div>
          <% end %>
        </div>

        <%!-- Account settings link --%>
        <div
          class="rounded-xl p-6"
          style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
        >
          <h2 class="text-lg font-semibold mb-3" style="color: var(--reader-fg)">Account</h2>
          <.link
            navigate={~p"/users/settings"}
            class="text-sm hover:underline"
            style="color: var(--reader-accent)"
          >
            Change email or password →
          </.link>
        </div>
      </div>
    </div>
    """
  end
end

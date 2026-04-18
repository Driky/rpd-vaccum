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
  alias RpdReader.Backup
  alias RpdReader.GoogleAuth

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    user = socket.assigns.current_scope.user
    passkeys = Accounts.list_passkeys(user)

    gdrive_redirect_uri = RpdReaderWeb.Endpoint.url() <> "/oauth/gdrive/callback"

    socket =
      assign(socket,
        passkeys: passkeys,
        page_title: "Settings",
        challenge: nil,
        backup_status: :idle,
        last_backup_at: nil,
        last_backup_result: nil,
        backup_steps: [],
        gdrive_connected: GoogleAuth.connected?(),
        gdrive_auth_url: GoogleAuth.authorization_url(gdrive_redirect_uri)
      )

    socket =
      if connected?(socket) do
        Phoenix.PubSub.subscribe(RpdReader.PubSub, "backup:status")
        Phoenix.PubSub.subscribe(RpdReader.PubSub, "backup:steps")
        %{status: status, last_run_at: last_run_at, last_result: last_result} = Backup.status()

        assign(socket,
          backup_status: status,
          last_backup_at: last_run_at,
          last_backup_result: last_result
        )
      else
        socket
      end

    {:ok, socket}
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

    case Base.url_decode64(id, padding: false) do
      {:ok, credential_id} ->
        Accounts.delete_passkey(user, credential_id)
        passkeys = Accounts.list_passkeys(user)
        {:noreply, assign(socket, :passkeys, passkeys)}

      :error ->
        {:noreply, put_flash(socket, :error, "Invalid passkey identifier.")}
    end
  end

  def handle_event("disconnect_gdrive", _params, socket) do
    GoogleAuth.clear_refresh_token()
    {:noreply, assign(socket, :gdrive_connected, false)}
  end

  def handle_event("run_backup", _params, socket) do
    case Backup.run() do
      {:ok, :started} ->
        {:noreply, assign(socket, backup_status: :running, backup_steps: [])}

      {:error, :already_running} ->
        {:noreply, put_flash(socket, :error, "Backup is already in progress.")}
    end
  end

  @impl Phoenix.LiveView
  def handle_info(
        {:backup_status, %{status: status, last_run_at: last_run_at, last_result: result}},
        socket
      ) do
    socket =
      assign(socket,
        backup_status: status,
        last_backup_at: last_run_at,
        last_backup_result: result
      )

    socket =
      case {status, result} do
        {:idle, :ok} ->
          put_flash(socket, :info, "Backup completed successfully.")

        {:idle, {:error, msg}} ->
          put_flash(socket, :error, "Backup failed: #{msg}")

        _ ->
          socket
      end

    {:noreply, socket}
  end

  def handle_info({:backup_step, %{step: step, result: result}}, socket) do
    entry = %{step: step, result: result}
    {:noreply, assign(socket, :backup_steps, socket.assigns.backup_steps ++ [entry])}
  end

  # ── Helpers ────────────────────────────────────────────────────────────────

  defp step_label(:vacuum_db), do: "Database snapshot"
  defp step_label(:create_archive), do: "Archive creation"
  defp step_label(:upload_archive), do: "Upload"
  defp step_label(:cleanup), do: "Cleanup"

  defp format_last_backup(nil), do: "Never"

  defp format_last_backup(%DateTime{} = dt) do
    Calendar.strftime(dt, "%b %d, %Y %H:%M UTC")
  end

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

        <.passkeys_section passkeys={@passkeys} />
        <.backup_section
          gdrive_connected={@gdrive_connected}
          gdrive_auth_url={@gdrive_auth_url}
          backup_status={@backup_status}
          last_backup_at={@last_backup_at}
          last_backup_result={@last_backup_result}
          backup_steps={@backup_steps}
        />
        <.account_section />
      </div>
    </div>
    """
  end

  # ── Function components ────────────────────────────────────────────────────

  attr :passkeys, :list, required: true

  defp passkeys_section(assigns) do
    ~H"""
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
                phx-value-id={Base.url_encode64(pk.credential_id, padding: false)}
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
    """
  end

  attr :gdrive_connected, :boolean, required: true
  attr :gdrive_auth_url, :string, required: true
  attr :backup_status, :any, required: true
  attr :last_backup_at, :any, required: true
  attr :last_backup_result, :any, required: true
  attr :backup_steps, :list, required: true

  defp backup_section(assigns) do
    ~H"""
    <div
      class="rounded-xl p-6 mb-6"
      style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
    >
      <div class="flex items-center justify-between mb-2">
        <h2 class="text-lg font-semibold" style="color: var(--reader-fg)">Backup</h2>
        <%= if @gdrive_connected do %>
          <div class="flex items-center gap-2">
            <span
              class="text-xs px-2 py-1 rounded-full font-medium"
              style="background-color: #dcfce7; color: #166534"
            >
              ✓ Connected
            </span>
            <button
              phx-click="disconnect_gdrive"
              class="text-xs hover:underline"
              style="color: var(--reader-fg-muted)"
            >
              Disconnect
            </button>
          </div>
        <% else %>
          <span
            class="text-xs px-2 py-1 rounded-full"
            style="background-color: var(--reader-border); color: var(--reader-fg-muted)"
          >
            Not connected
          </span>
        <% end %>
      </div>
      <p class="text-sm mb-4" style="color: var(--reader-fg-muted)">
        Backs up chapters and database to Google Drive.
      </p>
      <%= if @gdrive_connected do %>
        <p class="text-sm mb-4" style="color: var(--reader-fg-muted)">
          Last backup: {format_last_backup(@last_backup_at)}
          <%= if @last_backup_result == :ok do %>
            ✓
          <% end %>
        </p>
        <button
          id="backup-now-btn"
          phx-click="run_backup"
          disabled={@backup_status == :running}
          class="px-4 py-2 rounded-lg text-sm font-medium transition-opacity hover:opacity-80 disabled:opacity-50 disabled:cursor-not-allowed"
          style="background-color: var(--reader-accent); color: #fff"
        >
          <%= if @backup_status == :running do %>
            Backing up…
          <% else %>
            Backup now
          <% end %>
        </button>
        <%= if @backup_steps != [] do %>
          <div id="backup-step-log" class="mt-4 space-y-1">
            <%= for entry <- @backup_steps do %>
              <div class="flex items-center gap-2 text-sm">
                <%= case entry.result do %>
                  <% :ok -> %>
                    <.icon name="hero-check-circle" class="size-4 shrink-0 text-green-500" />
                    <span style="color: var(--reader-fg)">{step_label(entry.step)}</span>
                  <% {:error, msg} -> %>
                    <.icon name="hero-x-circle" class="size-4 shrink-0 text-red-500" />
                    <span style="color: var(--reader-fg)">{step_label(entry.step)}</span>
                    <span class="text-xs" style="color: var(--reader-fg-muted)">— {msg}</span>
                <% end %>
              </div>
            <% end %>
          </div>
        <% end %>
      <% else %>
        <a
          href={@gdrive_auth_url}
          class="inline-block px-4 py-2 rounded-lg text-sm font-medium transition-opacity hover:opacity-80"
          style="background-color: var(--reader-accent); color: #fff"
        >
          Connect Google Drive →
        </a>
      <% end %>
    </div>
    """
  end

  defp account_section(assigns) do
    ~H"""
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
    """
  end
end

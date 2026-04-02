defmodule RpdReaderWeb.InviteCodesLive do
  @moduledoc """
  Admin page for managing invite codes.

  Allows admins to:
  - View all invite codes with their status and usage details.
  - Create new codes with a configurable expiry (in days).
  - Invalidate valid codes to prevent future use.
  """

  use RpdReaderWeb, :live_view

  alias RpdReader.Invites
  alias RpdReader.Invites.InviteCode

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    codes = Invites.list_invite_codes()

    create_form =
      %InviteCode{}
      |> InviteCode.creation_changeset(%{expires_in_days: 7})
      |> to_form(as: :invite_code)

    {:ok,
     socket
     |> assign(:page_title, "Invite Codes")
     |> assign(:create_form, create_form)
     |> assign(:codes_empty?, codes == [])
     |> stream(:codes, codes)}
  end

  @impl Phoenix.LiveView
  def handle_params(_params, _uri, socket) do
    {:noreply, socket}
  end

  @impl Phoenix.LiveView
  def handle_event("create", %{"invite_code" => params}, socket) do
    admin = socket.assigns.current_scope.user

    case Invites.create_invite_code(admin, params) do
      {:ok, _code} ->
        {:noreply,
         socket
         |> put_flash(:info, "Invite code created.")
         |> reload_codes()
         |> reset_create_form()}

      {:error, changeset} ->
        {:noreply, assign(socket, create_form: to_form(changeset, as: :invite_code))}
    end
  end

  def handle_event("invalidate", %{"id" => id}, socket) do
    ic = Invites.get_invite_code!(String.to_integer(id))

    case Invites.invalidate_invite_code(ic) do
      {:ok, _} ->
        {:noreply,
         socket
         |> put_flash(:info, "Invite code invalidated.")
         |> reload_codes()}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Failed to invalidate invite code.")}
    end
  end

  defp reload_codes(socket) do
    codes = Invites.list_invite_codes()

    socket
    |> assign(:codes_empty?, codes == [])
    |> stream(:codes, codes, reset: true)
  end

  defp reset_create_form(socket) do
    form =
      %InviteCode{}
      |> InviteCode.creation_changeset(%{expires_in_days: 7})
      |> to_form(as: :invite_code)

    assign(socket, :create_form, form)
  end

  defp status_label(:valid), do: "Valid"
  defp status_label(:used), do: "Used"
  defp status_label(:expired), do: "Expired"
  defp status_label(:invalidated), do: "Invalidated"

  defp format_datetime(nil), do: "—"

  defp format_datetime(%DateTime{} = dt) do
    Calendar.strftime(dt, "%Y-%m-%d")
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div class="min-h-screen" style="background-color: var(--reader-bg)">
      <div class="max-w-4xl mx-auto px-4 py-12">
        <%!-- Header --%>
        <div class="mb-8">
          <.link
            navigate={~p"/"}
            class="text-sm hover:underline mb-3 inline-block"
            style="color: var(--reader-accent)"
          >
            ← Library
          </.link>
          <h1 class="text-3xl font-bold" style="color: var(--reader-fg)">Invite Codes</h1>
        </div>

        <%!-- Flash --%>
        <.flash kind={:info} flash={@flash} />
        <.flash kind={:error} flash={@flash} />

        <%!-- Creation form --%>
        <div
          class="rounded-xl p-6 mb-8"
          style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
        >
          <h2 class="text-lg font-semibold mb-4" style="color: var(--reader-fg)">
            Create invite code
          </h2>
          <.form
            for={@create_form}
            id="create-invite-form"
            phx-submit="create"
            class="flex gap-4 items-end"
          >
            <div class="flex-1">
              <.input
                field={@create_form[:expires_in_days]}
                type="number"
                label="Expires in (days)"
                min="1"
                max="365"
              />
            </div>
            <div class="pb-2">
              <button
                type="submit"
                class="px-4 py-2 rounded-lg text-sm font-semibold transition-opacity hover:opacity-80"
                style="background-color: var(--reader-accent); color: #fff"
              >
                Generate code
              </button>
            </div>
          </.form>
        </div>

        <%!-- Codes table --%>
        <div
          class="rounded-xl overflow-hidden"
          style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
        >
          <%= if @codes_empty? do %>
            <div class="p-8 text-center" style="color: var(--reader-fg-muted)">
              No invite codes yet. Create one above.
            </div>
          <% else %>
            <div class="overflow-x-auto">
              <table class="w-full text-sm">
                <thead>
                  <tr style="border-bottom: 1px solid var(--reader-border)">
                    <th
                      class="text-left px-4 py-3 font-semibold"
                      style="color: var(--reader-fg-muted)"
                    >
                      Code
                    </th>
                    <th
                      class="text-left px-4 py-3 font-semibold"
                      style="color: var(--reader-fg-muted)"
                    >
                      Created by
                    </th>
                    <th
                      class="text-left px-4 py-3 font-semibold"
                      style="color: var(--reader-fg-muted)"
                    >
                      Used by
                    </th>
                    <th
                      class="text-left px-4 py-3 font-semibold"
                      style="color: var(--reader-fg-muted)"
                    >
                      Expires
                    </th>
                    <th
                      class="text-left px-4 py-3 font-semibold"
                      style="color: var(--reader-fg-muted)"
                    >
                      Status
                    </th>
                    <th class="px-4 py-3"></th>
                  </tr>
                </thead>
                <tbody id="invite-codes" phx-update="stream">
                  <tr
                    :for={{dom_id, code} <- @streams.codes}
                    id={dom_id}
                    style="border-bottom: 1px solid var(--reader-border)"
                  >
                    <td class="px-4 py-3 font-mono font-semibold" style="color: var(--reader-accent)">
                      {code.code}
                    </td>
                    <td class="px-4 py-3" style="color: var(--reader-fg)">
                      {(code.created_by && code.created_by.email) || "—"}
                    </td>
                    <td class="px-4 py-3" style="color: var(--reader-fg-muted)">
                      {(code.used_by && code.used_by.email) || "—"}
                    </td>
                    <td class="px-4 py-3" style="color: var(--reader-fg-muted)">
                      {format_datetime(code.expires_at)}
                    </td>
                    <td class="px-4 py-3">
                      <%= case InviteCode.status(code) do %>
                        <% :valid -> %>
                          <span
                            class="px-2 py-0.5 rounded text-xs font-semibold"
                            style="background-color: var(--reader-accent); color: #fff"
                          >
                            {status_label(:valid)}
                          </span>
                        <% :used -> %>
                          <span
                            class="px-2 py-0.5 rounded text-xs font-semibold"
                            style="color: var(--reader-fg-muted)"
                          >
                            {status_label(:used)}
                          </span>
                        <% :expired -> %>
                          <span class="px-2 py-0.5 rounded text-xs font-semibold text-amber-500">
                            {status_label(:expired)}
                          </span>
                        <% :invalidated -> %>
                          <span class="px-2 py-0.5 rounded text-xs font-semibold text-red-500">
                            {status_label(:invalidated)}
                          </span>
                      <% end %>
                    </td>
                    <td class="px-4 py-3 text-right">
                      <%= if InviteCode.status(code) == :valid do %>
                        <button
                          phx-click="invalidate"
                          phx-value-id={code.id}
                          data-confirm="Invalidate this code? It can no longer be used to register."
                          class="px-3 py-1 rounded text-xs font-medium transition-opacity hover:opacity-70"
                          style="background-color: #fee2e2; color: #991b1b"
                        >
                          Invalidate
                        </button>
                      <% end %>
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>
          <% end %>
        </div>
      </div>
    </div>
    """
  end
end

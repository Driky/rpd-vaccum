defmodule RpdReaderWeb.SeriesVolumesComponent do
  @moduledoc """
  LiveComponent managing the volumes section of the series admin detail page.

  Handles its own state (volumes list, add-volume form) and all CRUD events,
  so the parent LiveView is free of volume-related event handlers. Flash
  messages are forwarded to the parent via `send(self(), {:put_flash, ...})`.
  """

  use RpdReaderWeb, :live_component

  alias RpdReader.Catalog
  alias RpdReader.Catalog.Volume

  @impl Phoenix.LiveComponent
  @spec update(%{series_id: integer()}, Phoenix.LiveView.Socket.t()) ::
          {:ok, Phoenix.LiveView.Socket.t()}
  def update(%{series_id: series_id}, socket) do
    {:ok,
     socket
     |> assign(:series_id, series_id)
     |> assign(:volumes, Catalog.list_volumes(series_id))
     |> assign(:add_volume_form, nil)}
  end

  @impl Phoenix.LiveComponent
  @spec handle_event(String.t(), map(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_event("open_add_volume", _params, socket) do
    form =
      %Volume{}
      |> Volume.changeset(%{})
      |> Map.put(:action, nil)
      |> to_form(as: :volume)

    {:noreply, assign(socket, :add_volume_form, form)}
  end

  def handle_event("close_add_volume", _params, socket) do
    {:noreply, assign(socket, :add_volume_form, nil)}
  end

  def handle_event("create_volume", %{"volume" => params}, socket) do
    series = Catalog.get_series!(socket.assigns.series_id)

    case Catalog.create_volume(series, params) do
      {:ok, _volume} ->
        send(self(), {:put_flash, :info, "Volume created."})

        {:noreply,
         socket
         |> assign(:volumes, Catalog.list_volumes(series.id))
         |> assign(:add_volume_form, nil)}

      {:error, changeset} ->
        {:noreply, assign(socket, :add_volume_form, to_form(changeset, as: :volume))}
    end
  end

  def handle_event("delete_volume", %{"id" => id_str}, socket) do
    case Catalog.delete_volume(String.to_integer(id_str)) do
      {:ok, _} ->
        send(self(), {:put_flash, :info, "Volume deleted."})
        {:noreply, assign(socket, :volumes, Catalog.list_volumes(socket.assigns.series_id))}

      {:error, _} ->
        send(self(), {:put_flash, :error, "Could not delete volume."})
        {:noreply, socket}
    end
  end

  @impl Phoenix.LiveComponent
  def render(assigns) do
    ~H"""
    <section
      class="mb-6 rounded-lg p-5"
      style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
      aria-labelledby="volumes-heading"
    >
      <div class="flex items-center justify-between mb-4">
        <h2 id="volumes-heading" class="text-lg font-semibold" style="color: var(--reader-fg)">
          Volumes
        </h2>
        <button
          phx-click="open_add_volume"
          phx-target={@myself}
          class="text-xs px-3 py-1.5 rounded transition-opacity hover:opacity-80"
          style="background-color: var(--reader-accent); color: #fff"
        >
          + Add Volume
        </button>
      </div>

      <%= if @volumes == [] do %>
        <p class="text-sm" style="color: var(--reader-fg-muted)">No volumes yet.</p>
      <% else %>
        <ul class="space-y-2">
          <%= for vol <- @volumes do %>
            <li
              class="flex items-center justify-between rounded px-3 py-2"
              style="background-color: var(--reader-bg); border: 1px solid var(--reader-border)"
            >
              <span style="color: var(--reader-fg)">
                Vol. {vol.number}{if vol.title, do: " — #{vol.title}"}
              </span>
              <button
                phx-click="delete_volume"
                phx-value-id={vol.id}
                phx-target={@myself}
                data-confirm={"Delete volume #{vol.number}?"}
                class="text-xs px-2 py-1 rounded transition-opacity hover:opacity-70"
                style="background-color: #fee2e2; color: #991b1b"
              >
                Delete
              </button>
            </li>
          <% end %>
        </ul>
      <% end %>

      <%= if @add_volume_form do %>
        <div class="mt-4 pt-4" style="border-top: 1px solid var(--reader-border)">
          <.form
            for={@add_volume_form}
            id="add-volume-form"
            phx-submit="create_volume"
            phx-target={@myself}
          >
            <div class="flex items-end gap-3">
              <div class="flex-1">
                <.input
                  field={@add_volume_form[:number]}
                  type="number"
                  label="Volume number"
                  min="1"
                />
              </div>
              <div class="flex-1">
                <.input
                  field={@add_volume_form[:title]}
                  type="text"
                  label="Title (optional)"
                  placeholder="Volume 1"
                />
              </div>
              <div class="flex gap-2 pb-2">
                <button
                  type="button"
                  phx-click="close_add_volume"
                  phx-target={@myself}
                  class="px-3 py-2 rounded text-sm transition-opacity hover:opacity-70"
                  style="background-color: var(--reader-border); color: var(--reader-fg)"
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  class="px-3 py-2 rounded text-sm transition-opacity hover:opacity-80"
                  style="background-color: var(--reader-accent); color: #fff"
                >
                  Create
                </button>
              </div>
            </div>
          </.form>
        </div>
      <% end %>
    </section>
    """
  end
end

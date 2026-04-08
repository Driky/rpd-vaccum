defmodule RpdReaderWeb.SeriesManagementLive do
  @moduledoc """
  Series management page.

  Allows users to:
  - Delete a series (removes the filesystem directory + all reading-progress records).
  - Override the scraped title/synopsis stored in meta.json. Overrides survive
    re-scraping because the scrapper only writes `title`/`synopsis`, never
    `title_override`/`synopsis_override`.
  """

  use RpdReaderWeb, :live_view

  alias RpdReader.Catalog
  alias RpdReader.Reading

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Series Management")
     |> assign(:series, Catalog.list_series())
     |> assign(:editing_slug, nil)
     |> assign(:edit_form, nil)
     |> assign(:modal_dirty, false)}
  end

  @impl Phoenix.LiveView
  def handle_params(_params, _uri, socket) do
    {:noreply, socket}
  end

  @impl Phoenix.LiveView
  def handle_event("open_edit", %{"slug" => slug}, socket) do
    meta = Catalog.read_meta(slug)
    series_info = Enum.find(socket.assigns.series, &(&1.slug == slug))

    # Pre-fill with override if present, otherwise use the (possibly scraped) value
    title_value =
      meta["title_override"] || meta["title"] || (series_info && series_info.title) || ""

    synopsis_value = meta["synopsis_override"] || meta["synopsis"] || ""

    form = to_form(%{"title" => title_value, "synopsis" => synopsis_value}, as: :edit)

    {:noreply,
     socket
     |> assign(:editing_slug, slug)
     |> assign(:edit_form, form)
     |> assign(:modal_dirty, false)}
  end

  def handle_event("edit_changed", _params, socket) do
    {:noreply, assign(socket, :modal_dirty, true)}
  end

  def handle_event("close_modal", _params, socket) do
    {:noreply,
     socket
     |> assign(:editing_slug, nil)
     |> assign(:edit_form, nil)
     |> assign(:modal_dirty, false)}
  end

  def handle_event("save_edit", %{"edit" => %{"title" => title, "synopsis" => synopsis}}, socket) do
    slug = socket.assigns.editing_slug

    case Catalog.update_series_overrides(slug, title, synopsis) do
      :ok ->
        {:noreply,
         socket
         |> assign(:editing_slug, nil)
         |> assign(:edit_form, nil)
         |> assign(:modal_dirty, false)
         |> assign(:series, Catalog.list_series())
         |> put_flash(:info, "Series updated.")}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, "Failed to save: #{inspect(reason)}")}
    end
  end

  def handle_event("delete_series", %{"slug" => slug}, socket) do
    series_entry = Enum.find(socket.assigns.series, &(&1.slug == slug))
    series_id = series_entry && series_entry.id

    if series_id, do: Reading.delete_series_progress(series_id)

    case Catalog.delete_series(slug) do
      :ok ->
        {:noreply,
         socket
         |> assign(:series, Catalog.list_series())
         |> put_flash(:info, "Series deleted.")}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, "Failed to delete: #{inspect(reason)}")}
    end
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div class="min-h-screen" style="background-color: var(--reader-bg)">
      <div class="max-w-3xl mx-auto px-4 py-12">
        <%!-- Header --%>
        <div class="mb-8">
          <.link
            navigate={~p"/"}
            class="text-sm hover:underline mb-3 inline-block"
            style="color: var(--reader-accent)"
          >
            ← Library
          </.link>
          <h1 class="text-3xl font-bold" style="color: var(--reader-fg)">Series Management</h1>
        </div>

        <%!-- Flash --%>
        <.flash kind={:info} flash={@flash} />
        <.flash kind={:error} flash={@flash} />

        <%!-- Series list --%>
        <%= if @series == [] do %>
          <div
            class="rounded-lg p-8 text-center"
            style="background-color: var(--reader-surface); color: var(--reader-fg-muted)"
          >
            <p class="text-lg">No series found.</p>
          </div>
        <% else %>
          <div class="grid gap-3">
            <%= for s <- @series do %>
              <div
                class="flex items-center gap-4 rounded-lg p-4"
                style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
              >
                <%!-- Cover thumbnail --%>
                <%= if s.cover_filename do %>
                  <img
                    src={~p"/covers/#{s.slug}"}
                    alt={s.title}
                    class="shrink-0 rounded object-cover"
                    style="width: 3rem; height: 4rem"
                  />
                <% else %>
                  <div
                    class="shrink-0 rounded flex items-center justify-center text-xs"
                    style="width: 3rem; height: 4rem; background-color: var(--reader-border); color: var(--reader-fg-muted)"
                  >
                    –
                  </div>
                <% end %>

                <%!-- Info --%>
                <div class="flex-1 min-w-0">
                  <p class="font-semibold" style="color: var(--reader-fg)">{s.title}</p>
                  <p class="text-sm mt-0.5" style="color: var(--reader-fg-muted)">
                    {s.slug} · {s.chapter_count} chapter{if s.chapter_count != 1, do: "s", else: ""}
                  </p>
                </div>

                <%!-- Actions --%>
                <div class="flex items-center gap-2 shrink-0">
                  <button
                    phx-click="open_edit"
                    phx-value-slug={s.slug}
                    class="px-3 py-1.5 rounded text-sm font-medium transition-opacity hover:opacity-70"
                    style="background-color: var(--reader-border); color: var(--reader-fg)"
                  >
                    Edit
                  </button>
                  <button
                    phx-click="delete_series"
                    phx-value-slug={s.slug}
                    data-confirm={"Delete \"#{s.title}\" and all #{s.chapter_count} chapters? This cannot be undone."}
                    class="px-3 py-1.5 rounded text-sm font-medium transition-opacity hover:opacity-70"
                    style="background-color: #fee2e2; color: #991b1b"
                  >
                    Delete
                  </button>
                </div>
              </div>
            <% end %>
          </div>
        <% end %>
      </div>
    </div>

    <%!-- Edit modal --%>
    <%= if @editing_slug do %>
      <div
        class="fixed inset-0 z-40 flex items-center justify-center p-4"
        style="background-color: rgba(0,0,0,0.5)"
        phx-click="close_modal"
        data-confirm={if @modal_dirty, do: "Discard unsaved changes?"}
      >
        <div
          class="w-full max-w-md rounded-xl p-6 shadow-2xl"
          onclick="event.stopPropagation()"
          style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
        >
          <h2 class="text-lg font-semibold mb-5" style="color: var(--reader-fg)">Edit Series</h2>
          <.form for={@edit_form} phx-submit="save_edit" phx-change="edit_changed">
            <div class="mb-4">
              <label
                for={@edit_form[:title].id}
                class="block text-sm font-medium mb-1"
                style="color: var(--reader-fg)"
              >
                Title
              </label>
              <input
                id={@edit_form[:title].id}
                name={@edit_form[:title].name}
                type="text"
                value={@edit_form[:title].value}
                class="w-full rounded-lg px-3 py-2 text-sm border"
                style="background-color: var(--reader-bg); color: var(--reader-fg); border-color: var(--reader-border); outline-color: var(--reader-accent)"
              />
            </div>
            <div class="mb-6">
              <label
                for={@edit_form[:synopsis].id}
                class="block text-sm font-medium mb-1"
                style="color: var(--reader-fg)"
              >
                Synopsis
              </label>
              <textarea
                id={@edit_form[:synopsis].id}
                name={@edit_form[:synopsis].name}
                rows="5"
                class="w-full rounded-lg px-3 py-2 text-sm border resize-y"
                style="background-color: var(--reader-bg); color: var(--reader-fg); border-color: var(--reader-border); outline-color: var(--reader-accent)"
              >{@edit_form[:synopsis].value}</textarea>
            </div>
            <div class="flex justify-end gap-3">
              <button
                type="button"
                phx-click="close_modal"
                data-confirm={if @modal_dirty, do: "Discard unsaved changes?"}
                class="px-4 py-2 rounded-lg text-sm font-medium transition-opacity hover:opacity-70"
                style="background-color: var(--reader-border); color: var(--reader-fg)"
              >
                Cancel
              </button>
              <button
                type="submit"
                class="px-4 py-2 rounded-lg text-sm font-medium transition-opacity hover:opacity-80"
                style="background-color: var(--reader-accent); color: #fff"
              >
                Save
              </button>
            </div>
          </.form>
        </div>
      </div>
    <% end %>
    """
  end
end

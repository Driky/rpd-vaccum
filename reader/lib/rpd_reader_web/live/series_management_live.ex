defmodule RpdReaderWeb.SeriesManagementLive do
  @moduledoc """
  Series management page (admin only).

  Allows admins to:
  - Create a new series (slug, title, format).
  - Create volumes for volumed series.
  - Override the scraped title/synopsis stored in meta.json. Overrides survive
    re-scraping because the scrapper only writes `title`/`synopsis`, never
    `title_override`/`synopsis_override`.
  - Delete a series (removes the filesystem directory + all reading-progress
    records).
  - Import a chapter from PDF (navigates to `PdfImportLive`).
  """

  use RpdReaderWeb, :live_view

  alias RpdReader.Catalog
  alias RpdReader.Catalog.{Series, Volume}
  alias RpdReader.Reading

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Series Management")
     |> assign(:series, Catalog.list_series())
     |> assign(:editing_slug, nil)
     |> assign(:edit_form, nil)
     |> assign(:modal_dirty, false)
     |> assign(:add_series_form, nil)
     |> assign(:add_volume_form, nil)
     |> assign(:add_volume_series_id, nil)}
  end

  @impl Phoenix.LiveView
  def handle_params(_params, _uri, socket) do
    {:noreply, socket}
  end

  # ── Add Series ────────────────────────────────────────────────────────────

  @impl Phoenix.LiveView
  def handle_event("open_add_series", _params, socket) do
    form = build_series_form(%{})
    {:noreply, assign(socket, :add_series_form, form)}
  end

  def handle_event("close_add_series", _params, socket) do
    {:noreply, assign(socket, :add_series_form, nil)}
  end

  def handle_event("create_series", %{"series" => params}, socket) do
    case Catalog.create_series(params) do
      {:ok, _series} ->
        {:noreply,
         socket
         |> assign(:add_series_form, nil)
         |> assign(:series, Catalog.list_series())
         |> put_flash(:info, "Series created.")}

      {:error, changeset} ->
        {:noreply, assign(socket, :add_series_form, to_form(changeset, as: :series))}
    end
  end

  # ── Add Volume ────────────────────────────────────────────────────────────

  def handle_event("open_add_volume", %{"series-id" => series_id}, socket) do
    series_id = String.to_integer(series_id)
    form = build_volume_form(%{})

    {:noreply,
     socket
     |> assign(:add_volume_series_id, series_id)
     |> assign(:add_volume_form, form)}
  end

  def handle_event("close_add_volume", _params, socket) do
    {:noreply,
     socket
     |> assign(:add_volume_series_id, nil)
     |> assign(:add_volume_form, nil)}
  end

  def handle_event("create_volume", %{"volume" => params}, socket) do
    series = Catalog.get_series!(socket.assigns.add_volume_series_id)

    case Catalog.create_volume(series, params) do
      {:ok, _volume} ->
        {:noreply,
         socket
         |> assign(:add_volume_series_id, nil)
         |> assign(:add_volume_form, nil)
         |> assign(:series, Catalog.list_series())
         |> put_flash(:info, "Volume created.")}

      {:error, changeset} ->
        {:noreply, assign(socket, :add_volume_form, to_form(changeset, as: :volume))}
    end
  end

  # ── Edit Series ────────────────────────────────────────────────────────────

  def handle_event("open_edit", %{"slug" => slug}, socket) do
    meta = Catalog.read_meta(slug)
    series_info = Enum.find(socket.assigns.series, &(&1.slug == slug))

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

  # ── Render ────────────────────────────────────────────────────────────────

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div class="min-h-screen" style="background-color: var(--reader-bg)">
      <div class="max-w-3xl mx-auto px-4 py-12">
        <%!-- Header --%>
        <div class="flex items-center justify-between mb-8">
          <div>
            <.link
              navigate={~p"/"}
              class="text-sm hover:underline mb-3 inline-block"
              style="color: var(--reader-accent)"
            >
              ← Library
            </.link>
            <h1 class="text-3xl font-bold" style="color: var(--reader-fg)">Series Management</h1>
          </div>
          <button
            id="open-add-series"
            phx-click="open_add_series"
            class="px-4 py-2 rounded-lg text-sm font-medium transition-opacity hover:opacity-80"
            style="background-color: var(--reader-accent); color: #fff"
          >
            + Add Series
          </button>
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
              <.series_row series={s} />
            <% end %>
          </div>
        <% end %>
      </div>
    </div>

    <.add_series_modal :if={@add_series_form} add_series_form={@add_series_form} />
    <.add_volume_modal :if={@add_volume_form} add_volume_form={@add_volume_form} />
    <.edit_series_modal
      :if={@editing_slug}
      edit_form={@edit_form}
      modal_dirty={@modal_dirty}
    />
    """
  end

  # ── Function components ────────────────────────────────────────────────────

  attr :series, :map, required: true

  defp series_row(assigns) do
    ~H"""
    <div
      data-series-slug={@series.slug}
      class="flex items-center gap-4 rounded-lg p-4"
      style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
    >
      <%!-- Cover thumbnail --%>
      <%= if @series.cover_filename do %>
        <img
          src={~p"/covers/#{@series.slug}"}
          alt={@series.title}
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
        <p class="font-semibold" style="color: var(--reader-fg)">{@series.title}</p>
        <p class="text-sm mt-0.5" style="color: var(--reader-fg-muted)">
          {@series.slug} · {@series.format} · {@series.chapter_count} chapter{if @series.chapter_count !=
                                                                                   1,
                                                                                 do: "s",
                                                                                 else: ""}
        </p>
        <div class="flex flex-wrap gap-1.5 mt-1.5">
          <%= if @series.missing_raw_count > 0 do %>
            <span
              class="text-xs px-2 py-0.5 rounded-full font-medium"
              style="background-color: #fef9c3; color: #854d0e"
            >
              {@series.missing_raw_count} without raw
            </span>
          <% end %>
          <%= if @series.missing_chapter_count > 0 do %>
            <span
              class="text-xs px-2 py-0.5 rounded-full font-medium"
              style="background-color: #fee2e2; color: #991b1b"
            >
              {@series.missing_chapter_count} missing chapter{if @series.missing_chapter_count != 1,
                do: "s",
                else: ""}
            </span>
          <% end %>
        </div>
      </div>

      <%!-- Actions --%>
      <div class="flex items-center gap-2 shrink-0">
        <%= if @series.format == "volumed" do %>
          <button
            id={"open-add-volume-#{@series.id}"}
            phx-click="open_add_volume"
            phx-value-series-id={@series.id}
            class="px-3 py-1.5 rounded text-sm font-medium transition-opacity hover:opacity-70"
            style="background-color: var(--reader-border); color: var(--reader-fg)"
          >
            + Vol
          </button>
        <% end %>
        <.link
          navigate={~p"/series-management/#{@series.id}/import"}
          class="px-3 py-1.5 rounded text-sm font-medium transition-opacity hover:opacity-70"
          style="background-color: var(--reader-border); color: var(--reader-fg)"
        >
          + Ch
        </.link>
        <button
          phx-click="open_edit"
          phx-value-slug={@series.slug}
          class="px-3 py-1.5 rounded text-sm font-medium transition-opacity hover:opacity-70"
          style="background-color: var(--reader-border); color: var(--reader-fg)"
        >
          Edit
        </button>
        <button
          phx-click="delete_series"
          phx-value-slug={@series.slug}
          data-confirm={"Delete \"#{@series.title}\" and all #{@series.chapter_count} chapters? This cannot be undone."}
          class="px-3 py-1.5 rounded text-sm font-medium transition-opacity hover:opacity-70"
          style="background-color: #fee2e2; color: #991b1b"
        >
          Delete
        </button>
      </div>
    </div>
    """
  end

  attr :add_series_form, :any, required: true

  defp add_series_modal(assigns) do
    ~H"""
    <div
      class="fixed inset-0 z-40 flex items-center justify-center p-4"
      style="background-color: rgba(0,0,0,0.5)"
    >
      <div
        class="w-full max-w-md rounded-xl p-6 shadow-2xl"
        phx-click-away="close_add_series"
        style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
      >
        <h2 class="text-lg font-semibold mb-5" style="color: var(--reader-fg)">Add Series</h2>
        <.form for={@add_series_form} id="add-series-form" phx-submit="create_series">
          <div class="mb-4">
            <.input
              field={@add_series_form[:slug]}
              type="text"
              label="Slug"
              placeholder="my-series-name"
            />
          </div>
          <div class="mb-4">
            <.input field={@add_series_form[:title]} type="text" label="Title" />
          </div>
          <div class="mb-6">
            <.input
              field={@add_series_form[:format]}
              type="select"
              label="Format"
              options={[{"Flat (no volumes)", "flat"}, {"Volumed", "volumed"}]}
            />
          </div>
          <div class="flex justify-end gap-3">
            <button
              type="button"
              phx-click="close_add_series"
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
              Create
            </button>
          </div>
        </.form>
      </div>
    </div>
    """
  end

  attr :add_volume_form, :any, required: true

  defp add_volume_modal(assigns) do
    ~H"""
    <div
      class="fixed inset-0 z-40 flex items-center justify-center p-4"
      style="background-color: rgba(0,0,0,0.5)"
    >
      <div
        class="w-full max-w-md rounded-xl p-6 shadow-2xl"
        phx-click-away="close_add_volume"
        style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
      >
        <h2 class="text-lg font-semibold mb-5" style="color: var(--reader-fg)">Add Volume</h2>
        <.form for={@add_volume_form} id="add-volume-form" phx-submit="create_volume">
          <div class="mb-4">
            <.input field={@add_volume_form[:number]} type="number" label="Volume Number" min="1" />
          </div>
          <div class="mb-6">
            <.input
              field={@add_volume_form[:title]}
              type="text"
              label="Title (optional)"
              placeholder="Volume 1"
            />
          </div>
          <div class="flex justify-end gap-3">
            <button
              type="button"
              phx-click="close_add_volume"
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
              Create
            </button>
          </div>
        </.form>
      </div>
    </div>
    """
  end

  attr :edit_form, :any, required: true
  attr :modal_dirty, :boolean, required: true

  defp edit_series_modal(assigns) do
    ~H"""
    <div
      class="fixed inset-0 z-40 flex items-center justify-center p-4"
      style="background-color: rgba(0,0,0,0.5)"
    >
      <div
        class="w-full max-w-md rounded-xl p-6 shadow-2xl"
        phx-click-away="close_modal"
        style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
      >
        <h2 class="text-lg font-semibold mb-5" style="color: var(--reader-fg)">Edit Series</h2>
        <.form for={@edit_form} phx-submit="save_edit" phx-change="edit_changed">
          <div class="mb-4">
            <.input field={@edit_form[:title]} type="text" label="Title" />
          </div>
          <div class="mb-6">
            <.input field={@edit_form[:synopsis]} type="textarea" label="Synopsis" rows="5" />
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
    """
  end

  # ── Private helpers ────────────────────────────────────────────────────────

  @spec build_series_form(map()) :: Phoenix.HTML.Form.t()
  defp build_series_form(params) do
    %Series{}
    |> Series.changeset(params)
    |> Map.put(:action, nil)
    |> to_form(as: :series)
  end

  @spec build_volume_form(map()) :: Phoenix.HTML.Form.t()
  defp build_volume_form(params) do
    %Volume{}
    |> Volume.changeset(params)
    |> Map.put(:action, nil)
    |> to_form(as: :volume)
  end
end

defmodule RpdReaderWeb.SeriesManagementLive do
  @moduledoc """
  Series management page (admin only).

  Allows admins to:
  - Create a new series (slug, title, format).
  - Create volumes for volumed series.
  - Upload a PDF to import a chapter.
  - Delete a series (removes the filesystem directory + all reading-progress records).
  - Override the scraped title/synopsis stored in meta.json. Overrides survive
    re-scraping because the scrapper only writes `title`/`synopsis`, never
    `title_override`/`synopsis_override`.
  """

  use RpdReaderWeb, :live_view

  alias RpdReader.Catalog
  alias RpdReader.Catalog.{Series, Volume}
  alias RpdReader.Reading
  alias RpdReader.Repo
  alias RpdReader.Scrapper.Workers.ImportPdfChapter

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
     |> assign(:add_volume_series_id, nil)
     |> assign(:upload_series_id, nil)
     |> assign(:upload_series_format, nil)
     |> assign(:upload_form, nil)
     |> assign(:pdf_job_id, nil)
     |> assign(:pdf_log, [])
     |> assign(:pdf_status, nil)
     |> allow_upload(:chapter_pdf, accept: ~w(.pdf), max_entries: 1)}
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
    series = Repo.get!(Series, socket.assigns.add_volume_series_id)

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

  # ── PDF Upload ────────────────────────────────────────────────────────────

  def handle_event("open_upload", %{"series-id" => series_id}, socket) do
    series_id = String.to_integer(series_id)
    series = Repo.get!(Series, series_id)

    form =
      to_form(%{"global_number" => "", "vol_number" => "", "volume_number" => ""}, as: :upload)

    {:noreply,
     socket
     |> assign(:upload_series_id, series_id)
     |> assign(:upload_series_format, series.format)
     |> assign(:upload_form, form)
     |> assign(:pdf_job_id, nil)
     |> assign(:pdf_log, [])
     |> assign(:pdf_status, nil)}
  end

  def handle_event("close_upload", _params, socket) do
    {:noreply,
     socket
     |> assign(:upload_series_id, nil)
     |> assign(:upload_series_format, nil)
     |> assign(:upload_form, nil)
     |> assign(:pdf_job_id, nil)
     |> assign(:pdf_log, [])
     |> assign(:pdf_status, nil)}
  end

  def handle_event("validate_upload", %{"upload" => params}, socket) do
    form = to_form(params, as: :upload)
    {:noreply, assign(socket, :upload_form, form)}
  end

  def handle_event("process_upload", %{"upload" => params}, socket) do
    series_id = socket.assigns.upload_series_id
    format = socket.assigns.upload_series_format
    global_number = parse_int(params["global_number"])
    vol_number = parse_int(params["vol_number"])
    volume_number = parse_int(params["volume_number"])

    volume_id =
      if format == "volumed" and vol_number do
        case Repo.get_by(Volume, series_id: series_id, number: vol_number) do
          nil -> nil
          vol -> vol.id
        end
      end

    stable_paths =
      consume_uploaded_entries(socket, :chapter_pdf, fn %{path: tmp_path}, _entry ->
        stable =
          Path.join(System.tmp_dir!(), "pdf_import_#{System.unique_integer([:positive])}.pdf")

        File.cp!(tmp_path, stable)
        {:ok, stable}
      end)

    case stable_paths do
      [stable_path] ->
        {:ok, job} =
          ImportPdfChapter.new(%{
            "series_id" => series_id,
            "global_number" => global_number,
            "volume_id" => volume_id,
            "volume_number" => volume_number,
            "pdf_path" => stable_path
          })
          |> Oban.insert()

        Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{job.id}")

        {:noreply,
         socket
         |> assign(:pdf_job_id, job.id)
         |> assign(:pdf_log, [])
         |> assign(:pdf_status, :running)}

      [] ->
        {:noreply, put_flash(socket, :error, "No PDF file selected.")}
    end
  end

  # ── Edit Series (existing) ────────────────────────────────────────────────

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

  # ── PubSub: async PDF import job ──────────────────────────────────────────

  @impl Phoenix.LiveView
  def handle_info({:scrape_log, _job_id, %{message: msg}}, socket) do
    {:noreply, update(socket, :pdf_log, &(&1 ++ [msg]))}
  end

  def handle_info({:job_state, _job_id, :completed}, socket) do
    {:noreply,
     socket
     |> assign(:pdf_status, {:done, :ok})
     |> assign(:series, Catalog.list_series())}
  end

  def handle_info({:job_state, _job_id, :discarded}, socket) do
    {:noreply, assign(socket, :pdf_status, {:done, :error})}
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
              <div
                data-series-slug={s.slug}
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
                    {s.slug} · {s.format} · {s.chapter_count} chapter{if s.chapter_count != 1,
                      do: "s",
                      else: ""}
                  </p>
                </div>

                <%!-- Actions --%>
                <div class="flex items-center gap-2 shrink-0">
                  <%= if s.format == "volumed" do %>
                    <button
                      id={"open-add-volume-#{s.id}"}
                      phx-click="open_add_volume"
                      phx-value-series-id={s.id}
                      class="px-3 py-1.5 rounded text-sm font-medium transition-opacity hover:opacity-70"
                      style="background-color: var(--reader-border); color: var(--reader-fg)"
                    >
                      + Vol
                    </button>
                  <% end %>
                  <button
                    phx-click="open_upload"
                    phx-value-series-id={s.id}
                    class="px-3 py-1.5 rounded text-sm font-medium transition-opacity hover:opacity-70"
                    style="background-color: var(--reader-border); color: var(--reader-fg)"
                  >
                    + Ch
                  </button>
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

    <%!-- Add Series modal --%>
    <%= if @add_series_form do %>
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
    <% end %>

    <%!-- Add Volume modal --%>
    <%= if @add_volume_form do %>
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
    <% end %>

    <%!-- PDF Upload modal --%>
    <%= if @upload_form do %>
      <div
        class="fixed inset-0 z-40 flex items-center justify-center p-4"
        style="background-color: rgba(0,0,0,0.5)"
      >
        <div
          class="w-full max-w-md rounded-xl p-6 shadow-2xl"
          style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
        >
          <h2 class="text-lg font-semibold mb-5" style="color: var(--reader-fg)">
            Add Chapter via PDF
          </h2>

          <%= if @pdf_status do %>
            <%!-- Log viewer step --%>
            <div
              id="pdf-log-viewer"
              class="mb-4 p-4 rounded-lg font-mono text-xs overflow-y-auto"
              style="background-color: var(--reader-bg); border: 1px solid var(--reader-border); max-height: 16rem"
            >
              <%= for line <- @pdf_log do %>
                <p style="color: var(--reader-fg)">{line}</p>
              <% end %>
              <%= if @pdf_status == :running do %>
                <p style="color: var(--reader-fg-muted)">▌</p>
              <% end %>
            </div>
            <%= if @pdf_status == {:done, :ok} do %>
              <div class="mb-3 p-3 rounded-lg bg-green-50 border border-green-300">
                <p class="text-sm font-medium text-green-800">Chapter imported successfully.</p>
              </div>
            <% end %>
            <%= if @pdf_status == {:done, :error} do %>
              <div class="mb-3 p-3 rounded-lg bg-red-50 border border-red-300">
                <p class="text-sm font-medium text-red-800">
                  Import failed — see log above for details.
                </p>
              </div>
            <% end %>
            <div class="flex justify-end">
              <button
                type="button"
                phx-click="close_upload"
                disabled={@pdf_status == :running}
                class="px-4 py-2 rounded-lg text-sm font-medium transition-opacity"
                style={
                  if @pdf_status == :running,
                    do:
                      "background-color: var(--reader-border); color: var(--reader-fg-muted); opacity: 0.5; cursor: not-allowed",
                    else: "background-color: var(--reader-border); color: var(--reader-fg)"
                }
              >
                Close
              </button>
            </div>
          <% else %>
            <%!-- Upload form step --%>
            <.form
              for={@upload_form}
              id="upload-chapter-form"
              phx-submit="process_upload"
              phx-change="validate_upload"
            >
              <div class="mb-4">
                <label class="block text-sm font-medium mb-2" style="color: var(--reader-fg)">
                  PDF File
                </label>
                <div
                  class="rounded-lg p-4 text-center border-2 border-dashed"
                  style="border-color: var(--reader-border)"
                  phx-drop-target={@uploads.chapter_pdf.ref}
                >
                  <label
                    class="cursor-pointer text-sm"
                    style="color: var(--reader-accent)"
                  >
                    <.live_file_input upload={@uploads.chapter_pdf} class="hidden" />
                    Click to select or drag a PDF here
                  </label>
                  <%= for entry <- @uploads.chapter_pdf.entries do %>
                    <p class="mt-2 text-sm" style="color: var(--reader-fg)">{entry.client_name}</p>
                    <%= for err <- upload_errors(@uploads.chapter_pdf, entry) do %>
                      <p class="text-sm text-red-500">{error_to_string(err)}</p>
                    <% end %>
                  <% end %>
                </div>
              </div>
              <%= if @upload_series_format == "volumed" do %>
                <div class="mb-4">
                  <.input
                    field={@upload_form[:vol_number]}
                    type="number"
                    label="Volume Number"
                    min="1"
                  />
                </div>
                <div class="mb-6">
                  <.input
                    field={@upload_form[:volume_number]}
                    type="number"
                    label="Chapter Number (within volume)"
                    min="1"
                  />
                </div>
              <% else %>
                <div class="mb-4">
                  <.input
                    field={@upload_form[:global_number]}
                    type="number"
                    label="Chapter Number (global)"
                    min="1"
                  />
                </div>
                <div class="mb-6">
                  <.input
                    field={@upload_form[:volume_number]}
                    type="number"
                    label="Volume Chapter Number (optional)"
                    min="1"
                  />
                </div>
              <% end %>
              <div class="flex justify-end gap-3">
                <button
                  type="button"
                  phx-click="close_upload"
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
                  Process PDF
                </button>
              </div>
            </.form>
          <% end %>
        </div>
      </div>
    <% end %>

    <%!-- Edit modal (existing) --%>
    <%= if @editing_slug do %>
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
    <% end %>
    """
  end

  # ── Private helpers ───────────────────────────────────────────────────────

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

  @spec parse_int(String.t() | nil) :: pos_integer() | nil
  defp parse_int(nil), do: nil
  defp parse_int(""), do: nil

  defp parse_int(str) do
    case Integer.parse(str) do
      {n, _} -> n
      :error -> nil
    end
  end

  @spec error_to_string(atom()) :: String.t()
  defp error_to_string(:too_large), do: "File too large"
  defp error_to_string(:not_accepted), do: "Only PDF files are accepted"
  defp error_to_string(:too_many_files), do: "Only one file at a time"
  defp error_to_string(err), do: "Upload error: #{inspect(err)}"
end

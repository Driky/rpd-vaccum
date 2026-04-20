defmodule RpdReaderWeb.SeriesAdminLive do
  @moduledoc """
  Admin series list page at `/admin/series`.

  Shows all series as navigation cards with health indicators (chapter count,
  missing-chapters badge, missing-raw badge). Provides a [+ New Series] modal
  to start a scrape job and navigate to the detail page. Includes a multi-job
  log viewer that tracks active scrape jobs started from the quick-action buttons.
  """

  use RpdReaderWeb, :live_view

  import RpdReaderWeb.AdminComponents

  alias RpdReader.Catalog
  alias RpdReader.Scrapper.Workers.ScrapeSeriesPage

  @impl Phoenix.LiveView
  @spec mount(map(), map(), Phoenix.LiveView.Socket.t()) ::
          {:ok, Phoenix.LiveView.Socket.t()}
  def mount(_params, _session, socket) do
    if connected?(socket) do
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:series_list")
    end

    {:ok,
     socket
     |> assign(:page_title, "Series Admin")
     |> assign(:series, Catalog.list_series())
     |> assign(:active_jobs, [])
     |> assign(:selected_job_id, nil)
     |> assign(:show_modal, false)
     |> assign(:modal_url, "")
     |> assign(:modal_error, nil)}
  end

  @impl Phoenix.LiveView
  @spec handle_params(map(), String.t(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_params(_params, _uri, socket) do
    {:noreply, socket}
  end

  @impl Phoenix.LiveView
  @spec handle_info(term(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_info({:series_list_updated}, socket) do
    {:noreply, assign(socket, :series, Catalog.list_series())}
  end

  def handle_info({:scrape_log, job_id, %{level: level, message: message}}, socket) do
    {:noreply, append_job_log(socket, job_id, %{level: level, message: message})}
  end

  def handle_info({:job_state, job_id, state}, socket) do
    {:noreply, update_job_status(socket, job_id, state)}
  end

  def handle_info(_msg, socket), do: {:noreply, socket}

  @impl Phoenix.LiveView
  @spec handle_event(String.t(), map(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_event("open_modal", _params, socket) do
    {:noreply,
     socket
     |> assign(:show_modal, true)
     |> assign(:modal_url, "")
     |> assign(:modal_error, nil)}
  end

  def handle_event("close_modal", _params, socket) do
    {:noreply, assign(socket, :show_modal, false)}
  end

  def handle_event("create_series", %{"url" => url}, socket) do
    url = String.trim(url)

    if url == "" do
      {:noreply, assign(socket, :modal_error, "URL cannot be blank")}
    else
      slug = extract_slug(url)
      {:ok, _} = Catalog.upsert_series(%{slug: slug, title: slug})

      {:ok, job} =
        ScrapeSeriesPage.new(%{"series_url" => url, "slug_override" => slug})
        |> Oban.insert()

      if connected?(socket) do
        Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{job.id}")
      end

      job_entry = %{id: job.id, label: slug, log: [], status: :running}
      selected = socket.assigns.selected_job_id || job.id

      {:noreply,
       socket
       |> assign(:show_modal, false)
       |> assign(:modal_error, nil)
       |> assign(:active_jobs, [job_entry | socket.assigns.active_jobs])
       |> assign(:selected_job_id, selected)
       |> push_navigate(to: ~p"/admin/series/#{slug}")}
    end
  end

  def handle_event("fetch_chapter_list", %{"slug" => slug, "url" => url}, socket) do
    {:ok, job} =
      ScrapeSeriesPage.new(%{"series_url" => url, "slug_override" => slug})
      |> Oban.insert()

    if connected?(socket) do
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{job.id}")
    end

    job_entry = %{id: job.id, label: slug, log: [], status: :running}
    selected = socket.assigns.selected_job_id || job.id

    {:noreply,
     socket
     |> assign(:active_jobs, [job_entry | socket.assigns.active_jobs])
     |> assign(:selected_job_id, selected)}
  end

  def handle_event("select_job", %{"job_id" => job_id_str}, socket) do
    {:noreply, assign(socket, :selected_job_id, String.to_integer(job_id_str))}
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div class="min-h-screen" style="background-color: var(--reader-bg)">
      <div class="max-w-5xl mx-auto px-4 py-8">
        <.flash kind={:info} flash={@flash} />
        <.flash kind={:error} flash={@flash} />

        <div class="flex items-center justify-between mb-6">
          <div>
            <.link
              navigate={~p"/"}
              class="text-sm hover:underline mb-2 inline-block"
              style="color: var(--reader-accent)"
            >
              ← Library
            </.link>
            <h1 class="text-3xl font-bold" style="color: var(--reader-fg)">Series Admin</h1>
          </div>
          <button
            phx-click="open_modal"
            class="px-4 py-2 rounded-lg text-sm font-medium transition-opacity hover:opacity-80"
            style="background-color: var(--reader-accent); color: #fff"
          >
            + New Series
          </button>
        </div>

        <%= if @active_jobs != [] do %>
          <.job_log_viewer active_jobs={@active_jobs} selected_job_id={@selected_job_id} />
        <% end %>

        <h2 class="text-lg font-semibold mb-4" style="color: var(--reader-fg)">
          Series ({length(@series)})
        </h2>

        <%= if @series == [] do %>
          <div
            class="rounded-lg p-8 text-center"
            style="background-color: var(--reader-surface); color: var(--reader-fg-muted)"
          >
            <p>No series yet. Use [+ New Series] to add one.</p>
          </div>
        <% else %>
          <div class="grid gap-3">
            <%= for s <- @series do %>
              <.series_admin_card series={s} />
            <% end %>
          </div>
        <% end %>
      </div>

      <%= if @show_modal do %>
        <.new_series_modal modal_error={@modal_error} modal_url={@modal_url} />
      <% end %>
    </div>
    """
  end

  # ── Function components ────────────────────────────────────────────────────

  attr :series, :map, required: true

  defp series_admin_card(assigns) do
    ~H"""
    <div
      class="rounded-lg"
      style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
    >
      <div class="flex items-center gap-3 p-4">
        <.link navigate={~p"/admin/series/#{@series.slug}"} class="flex-1 min-w-0 group">
          <span class="font-semibold group-hover:underline" style="color: var(--reader-fg)">
            {@series.title}
          </span>
          <div class="flex items-center gap-2 mt-1 flex-wrap">
            <span class="text-sm" style="color: var(--reader-fg-muted)">
              {@series.chapter_count} ch
            </span>
            <%= if @series.missing_chapter_count > 0 do %>
              <span
                class="text-xs px-1.5 py-0.5 rounded font-medium"
                style="background-color: #fee2e2; color: #991b1b"
              >
                {@series.missing_chapter_count} gaps
              </span>
            <% end %>
            <%= if @series.missing_raw_count > 0 do %>
              <span
                class="text-xs px-1.5 py-0.5 rounded font-medium"
                style="background-color: #fef3c7; color: #92400e"
              >
                {@series.missing_raw_count} no raw
              </span>
            <% end %>
            <%= if @series.reparse_count > 0 do %>
              <span
                class="text-xs px-1.5 py-0.5 rounded font-medium"
                style="background-color: #fff7ed; color: #c2410c"
              >
                {@series.reparse_count} reparse
              </span>
            <% end %>
          </div>
        </.link>

        <%= if @series.source_urls != [] do %>
          <button
            phx-click="fetch_chapter_list"
            phx-value-slug={@series.slug}
            phx-value-url={List.first(@series.source_urls).url}
            class="shrink-0 text-xs px-3 py-1.5 rounded transition-opacity hover:opacity-80"
            style="background-color: var(--reader-border); color: var(--reader-fg)"
          >
            ↺ Fetch
          </button>
        <% end %>
      </div>
    </div>
    """
  end

  attr :active_jobs, :list, required: true
  attr :selected_job_id, :any, required: true

  defp job_log_viewer(assigns) do
    selected = Enum.find(assigns.active_jobs, fn j -> j.id == assigns.selected_job_id end)

    assigns =
      assigns
      |> assign(:selected_log, (selected && selected.log) || [])
      |> assign(:selected_status, (selected && selected.status) || :idle)

    ~H"""
    <div
      class="mb-6 rounded-lg p-4"
      style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
    >
      <div class="flex items-center gap-3 mb-3">
        <label class="text-sm font-medium shrink-0" style="color: var(--reader-fg)">
          Active job:
        </label>
        <select
          phx-change="select_job"
          name="job_id"
          class="text-sm rounded px-2 py-1 border"
          style="background-color: var(--reader-bg); color: var(--reader-fg); border-color: var(--reader-border)"
        >
          <%= for job <- @active_jobs do %>
            <option value={job.id} selected={job.id == @selected_job_id}>
              {job.label}
            </option>
          <% end %>
        </select>
      </div>
      <.log_viewer id="admin-job-log" log={@selected_log} status={@selected_status} />
    </div>
    """
  end

  attr :modal_error, :any, required: true
  attr :modal_url, :string, required: true

  defp new_series_modal(assigns) do
    ~H"""
    <div
      class="fixed inset-0 z-50 flex items-center justify-center"
      style="background-color: rgba(0,0,0,0.5)"
    >
      <div class="rounded-lg p-6 w-full max-w-md mx-4" style="background-color: var(--reader-surface)">
        <h2 class="text-lg font-semibold mb-4" style="color: var(--reader-fg)">New Series</h2>
        <form phx-submit="create_series" id="new-series-form">
          <label class="block text-sm mb-1" style="color: var(--reader-fg-muted)">
            Series URL
          </label>
          <input
            type="url"
            name="url"
            value={@modal_url}
            placeholder="https://…/series/series-slug"
            class="w-full rounded-lg px-3 py-2 text-sm border mb-2"
            style="background-color: var(--reader-bg); color: var(--reader-fg); border-color: var(--reader-border); outline-color: var(--reader-accent)"
          />
          <%= if @modal_error do %>
            <p class="text-sm mb-3" style="color: #ef4444">{@modal_error}</p>
          <% end %>
          <div class="flex justify-end gap-2 mt-4">
            <button
              type="button"
              phx-click="close_modal"
              class="px-4 py-2 text-sm rounded-lg transition-opacity hover:opacity-80"
              style="background-color: var(--reader-border); color: var(--reader-fg)"
            >
              Cancel
            </button>
            <button
              type="submit"
              class="px-4 py-2 text-sm rounded-lg transition-opacity hover:opacity-80"
              style="background-color: var(--reader-accent); color: #fff"
            >
              Start Scrape
            </button>
          </div>
        </form>
      </div>
    </div>
    """
  end

  # ── Private helpers ────────────────────────────────────────────────────────

  @spec extract_slug(String.t()) :: String.t()
  defp extract_slug(url) do
    url
    |> URI.parse()
    |> Map.get(:path, "")
    |> String.split("/")
    |> Enum.reject(&(&1 == ""))
    |> List.last()
    |> Kernel.||("")
    |> String.trim()
  end

  @spec append_job_log(Phoenix.LiveView.Socket.t(), integer(), map()) ::
          Phoenix.LiveView.Socket.t()
  defp append_job_log(socket, job_id, entry) do
    jobs =
      Enum.map(socket.assigns.active_jobs, fn job ->
        if job.id == job_id do
          log = Enum.take(job.log ++ [entry], -300)
          %{job | log: log}
        else
          job
        end
      end)

    assign(socket, :active_jobs, jobs)
  end

  @spec update_job_status(Phoenix.LiveView.Socket.t(), integer(), atom()) ::
          Phoenix.LiveView.Socket.t()
  defp update_job_status(socket, job_id, state) do
    jobs =
      Enum.map(socket.assigns.active_jobs, fn job ->
        if job.id == job_id, do: %{job | status: state}, else: job
      end)

    assign(socket, :active_jobs, jobs)
  end
end

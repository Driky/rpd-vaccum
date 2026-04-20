defmodule RpdReaderWeb.SeriesAdminShowLive do
  @moduledoc """
  Per-series admin detail page at `/admin/series/:slug`.

  Sections: health indicators, metadata editing (title/synopsis overrides),
  chapter list with delete controls, volumes management (via `SeriesVolumesComponent`),
  danger zone (delete), series-scoped job log viewer, and an operations stub.
  """

  use RpdReaderWeb, :live_view

  import RpdReaderWeb.AdminComponents

  alias RpdReader.Catalog
  alias RpdReader.Reading
  alias RpdReader.Scrapper.JobQueries
  alias RpdReader.Scrapper.Workers.ScrapeSeriesPage

  @impl Phoenix.LiveView
  @spec mount(map(), map(), Phoenix.LiveView.Socket.t()) ::
          {:ok, Phoenix.LiveView.Socket.t()}
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:series_info, nil)
     |> assign(:chapters, [])
     |> assign(:deleting_chapter_id, nil)
     |> assign(:active_jobs, [])
     |> assign(:selected_job_id, nil)
     |> assign(:metadata_form, nil)}
  end

  @impl Phoenix.LiveView
  @spec handle_params(map(), String.t(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_params(%{"slug" => slug}, _uri, socket) do
    case Catalog.get_series_meta(slug) do
      nil ->
        {:noreply, push_navigate(socket, to: ~p"/admin/series")}

      series_info ->
        {active_jobs, selected_id} = load_active_jobs(socket, series_info.id)

        {:noreply,
         socket
         |> assign(:page_title, "Admin — #{series_info.title}")
         |> assign(:series_info, series_info)
         |> assign(:chapters, Catalog.list_chapters_with_gaps(series_info.slug))
         |> assign(:deleting_chapter_id, nil)
         |> assign(:active_jobs, active_jobs)
         |> assign(:selected_job_id, selected_id)
         |> assign(:metadata_form, build_metadata_form(series_info))}
    end
  end

  @impl Phoenix.LiveView
  @spec handle_info(term(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_info({:put_flash, level, msg}, socket) do
    {:noreply, put_flash(socket, level, msg)}
  end

  def handle_info({:scrape_log, job_id, %{level: level, message: message}}, socket) do
    {:noreply, append_job_log(socket, job_id, %{level: level, message: message})}
  end

  def handle_info({:job_state, job_id, state}, socket) when state in [:completed, :discarded] do
    {:noreply, remove_finished_job(socket, job_id)}
  end

  def handle_info({:job_state, job_id, state}, socket) do
    {:noreply, update_job_status(socket, job_id, state)}
  end

  def handle_info(_msg, socket), do: {:noreply, socket}

  @impl Phoenix.LiveView
  @spec handle_event(String.t(), map(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_event("save_metadata", %{"metadata" => params}, socket) do
    slug = socket.assigns.series_info.slug

    case Catalog.update_series_overrides(slug, params["title"], params["synopsis"]) do
      :ok ->
        series_info = Catalog.get_series_meta(slug)

        {:noreply,
         socket
         |> assign(:series_info, series_info)
         |> assign(:metadata_form, build_metadata_form(series_info))
         |> put_flash(:info, "Series metadata updated.")}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, "Failed to save: #{inspect(reason)}")}
    end
  end

  def handle_event("delete_series", %{"confirm_name" => confirm}, socket) do
    series_info = socket.assigns.series_info

    if String.trim(confirm) == series_info.slug do
      Reading.delete_series_progress(series_info.id)

      case Catalog.delete_series(series_info.slug) do
        :ok ->
          {:noreply, push_navigate(socket, to: ~p"/admin/series")}

        {:error, reason} ->
          {:noreply, put_flash(socket, :error, "Failed to delete: #{inspect(reason)}")}
      end
    else
      {:noreply, put_flash(socket, :error, "Type the series slug exactly to confirm deletion.")}
    end
  end

  def handle_event("confirm_delete_chapter", %{"chapter-id" => id_str}, socket) do
    {:noreply, assign(socket, :deleting_chapter_id, String.to_integer(id_str))}
  end

  def handle_event("cancel_delete_chapter", _params, socket) do
    {:noreply, assign(socket, :deleting_chapter_id, nil)}
  end

  def handle_event("delete_chapter", %{"chapter-id" => id_str}, socket) do
    chapter_id = String.to_integer(id_str)
    Catalog.delete_chapter(chapter_id)

    series_slug = socket.assigns.series_info.slug

    {:noreply,
     socket
     |> assign(:chapters, Catalog.list_chapters_with_gaps(series_slug))
     |> assign(:deleting_chapter_id, nil)}
  end

  def handle_event("fetch_chapter_list", _params, socket) do
    series_info = socket.assigns.series_info

    case List.first(series_info.source_urls) do
      nil ->
        {:noreply, put_flash(socket, :error, "No source URL configured for this series.")}

      %{url: url} ->
        {:ok, job} =
          ScrapeSeriesPage.new(%{"series_url" => url, "slug_override" => series_info.slug})
          |> Oban.insert()

        if connected?(socket) do
          Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{job.id}")
        end

        job_entry = %{
          id: job.id,
          label: job_label("ScrapeSeriesPage"),
          log: [],
          status: :running
        }

        selected = socket.assigns.selected_job_id || job.id

        {:noreply,
         socket
         |> assign(:active_jobs, [job_entry | socket.assigns.active_jobs])
         |> assign(:selected_job_id, selected)}
    end
  end

  def handle_event("select_job", %{"job_id" => job_id_str}, socket) do
    {:noreply, assign(socket, :selected_job_id, String.to_integer(job_id_str))}
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div class="min-h-screen" style="background-color: var(--reader-bg)">
      <div class="max-w-4xl mx-auto px-4 py-8">
        <.flash kind={:info} flash={@flash} />
        <.flash kind={:error} flash={@flash} />

        <div class="mb-6">
          <.link
            navigate={~p"/admin/series"}
            class="text-sm hover:underline mb-2 inline-block"
            style="color: var(--reader-accent)"
          >
            ← Series Admin
          </.link>
          <%= if @series_info do %>
            <h1 class="text-3xl font-bold" style="color: var(--reader-fg)">{@series_info.title}</h1>
            <p class="text-sm mt-1" style="color: var(--reader-fg-muted)">
              {@series_info.slug} · {@series_info.format}
            </p>
          <% end %>
        </div>

        <%= if @series_info do %>
          <%= if @active_jobs != [] do %>
            <.job_log_viewer
              id="series-job-log"
              active_jobs={@active_jobs}
              selected_job_id={@selected_job_id}
            />
          <% end %>

          <.health_section series_info={@series_info} />
          <.metadata_section metadata_form={@metadata_form} />
          <.chapter_list_section chapters={@chapters} deleting_chapter_id={@deleting_chapter_id} />

          <%= if @series_info.format == "volumed" do %>
            <.live_component
              module={RpdReaderWeb.SeriesVolumesComponent}
              id="series-volumes"
              series_id={@series_info.id}
            />
          <% end %>

          <.operations_stub />
          <.danger_zone series_info={@series_info} />
        <% end %>
      </div>
    </div>
    """
  end

  # ── Function components ────────────────────────────────────────────────────

  attr :chapters, :list, required: true
  attr :deleting_chapter_id, :integer, default: nil

  defp chapter_list_section(assigns) do
    ~H"""
    <section
      class="mb-6 rounded-lg p-5"
      style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
      aria-labelledby="chapters-heading"
    >
      <h2 id="chapters-heading" class="text-lg font-semibold mb-4" style="color: var(--reader-fg)">
        Chapters
      </h2>
      <%= if @chapters == [] do %>
        <p class="text-sm" style="color: var(--reader-fg-muted)">No chapters found.</p>
      <% else %>
        <div>
          <%= for chapter <- @chapters do %>
            <%= cond do %>
              <% Map.get(chapter, :missing) -> %>
                <.admin_missing_chapter_row chapter={chapter} />
              <% @deleting_chapter_id == chapter.id -> %>
                <.admin_chapter_delete_confirm_row chapter={chapter} />
              <% true -> %>
                <.admin_chapter_row chapter={chapter} />
            <% end %>
          <% end %>
        </div>
      <% end %>
    </section>
    """
  end

  attr :chapter, :map, required: true

  defp admin_chapter_row(assigns) do
    ~H"""
    <div
      class="flex items-center gap-3 px-1 py-3"
      style="border-bottom: 1px solid var(--reader-border)"
    >
      <span
        class="shrink-0 tabular-nums text-right"
        style="font-family: 'JetBrains Mono', monospace; font-size: 0.6875rem; min-width: 2.75rem; color: var(--reader-fg-muted)"
      >
        {@chapter.number}
      </span>
      <span class="flex-1 min-w-0 text-sm" style="color: var(--reader-fg)">
        {@chapter.title}
      </span>
      <button
        phx-click="confirm_delete_chapter"
        phx-value-chapter-id={@chapter.id}
        class="shrink-0 w-7 h-7 flex items-center justify-center rounded transition-opacity hover:opacity-70"
        style="color: var(--reader-fg-muted); opacity: 0.5"
        aria-label={"Delete chapter #{@chapter.number}"}
      >
        <.icon name="hero-trash" class="w-4 h-4" />
      </button>
    </div>
    """
  end

  attr :chapter, :map, required: true

  defp admin_chapter_delete_confirm_row(assigns) do
    ~H"""
    <div
      class="flex items-center gap-3 px-1 py-3"
      style="border-bottom: 1px solid var(--reader-border)"
    >
      <span class="flex-1 text-sm" style="color: var(--reader-fg)">
        Delete <strong>{@chapter.title}</strong>? This cannot be undone.
      </span>
      <button
        phx-click="cancel_delete_chapter"
        class="px-3 py-1.5 rounded text-xs font-medium transition-opacity hover:opacity-70"
        style="background-color: var(--reader-surface); color: var(--reader-fg); border: 1px solid var(--reader-border)"
      >
        Cancel
      </button>
      <button
        phx-click="delete_chapter"
        phx-value-chapter-id={@chapter.id}
        class="px-3 py-1.5 rounded text-xs font-medium transition-opacity hover:opacity-70"
        style="background-color: #fca5a5; color: #7f1d1d"
      >
        Delete
      </button>
    </div>
    """
  end

  attr :chapter, :map, required: true

  defp admin_missing_chapter_row(assigns) do
    ~H"""
    <div
      class="flex items-center gap-3 px-1 py-3"
      style="border-bottom: 1px dashed var(--reader-border)"
      aria-label={"Missing chapter #{@chapter.number}"}
    >
      <span
        class="shrink-0 tabular-nums text-right"
        style="font-family: 'JetBrains Mono', monospace; font-size: 0.6875rem; min-width: 2.75rem; color: var(--reader-fg-muted); opacity: 0.35"
      >
        {@chapter.number}
      </span>
      <span
        class="text-xs font-semibold uppercase tracking-widest"
        style="color: var(--reader-fg-muted); opacity: 0.4; letter-spacing: 0.12em"
      >
        · · · Missing · · ·
      </span>
    </div>
    """
  end

  attr :series_info, :map, required: true

  defp health_section(assigns) do
    ~H"""
    <section
      class="mb-6 rounded-lg p-5"
      style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
      aria-labelledby="health-heading"
    >
      <div class="flex items-center justify-between mb-4">
        <h2 id="health-heading" class="text-lg font-semibold" style="color: var(--reader-fg)">
          Health
        </h2>
        <%= if @series_info.source_urls != [] do %>
          <button
            phx-click="fetch_chapter_list"
            class="text-xs px-3 py-1.5 rounded transition-opacity hover:opacity-80"
            style="background-color: var(--reader-border); color: var(--reader-fg)"
          >
            ↺ Re-fetch chapter list
          </button>
        <% end %>
      </div>
      <dl class="flex flex-wrap gap-4">
        <.health_metric label="Chapters" value={@series_info.chapter_count} color="default" />
        <.health_metric
          label="Missing"
          value={@series_info.missing_chapter_count}
          color={if @series_info.missing_chapter_count > 0, do: "red", else: "default"}
        />
        <.health_metric
          label="No raw"
          value={@series_info.missing_raw_count}
          color={if @series_info.missing_raw_count > 0, do: "yellow", else: "default"}
        />
        <.health_metric
          label="Reparse"
          value={@series_info.reparse_count}
          color={if @series_info.reparse_count > 0, do: "orange", else: "default"}
        />
      </dl>
    </section>
    """
  end

  attr :label, :string, required: true
  attr :value, :integer, required: true
  attr :color, :string, required: true

  defp health_metric(assigns) do
    ~H"""
    <div class="flex flex-col items-center px-4 py-2 rounded-lg" style={health_metric_style(@color)}>
      <dt class="text-xs font-medium">{@label}</dt>
      <dd class="text-2xl font-bold">{@value}</dd>
    </div>
    """
  end

  defp health_metric_style("red"), do: "background-color: #fee2e2; color: #991b1b"
  defp health_metric_style("yellow"), do: "background-color: #fef9c3; color: #854d0e"
  defp health_metric_style("orange"), do: "background-color: #ffedd5; color: #c2410c"

  defp health_metric_style(_),
    do: "background-color: var(--reader-border); color: var(--reader-fg)"

  attr :metadata_form, :any, required: true

  defp metadata_section(assigns) do
    ~H"""
    <section
      class="mb-6 rounded-lg p-5"
      style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
      aria-labelledby="metadata-heading"
    >
      <h2 id="metadata-heading" class="text-lg font-semibold mb-4" style="color: var(--reader-fg)">
        Metadata Overrides
      </h2>
      <.form for={@metadata_form} id="metadata-form" phx-submit="save_metadata">
        <div class="mb-4">
          <.input
            field={@metadata_form[:title]}
            type="text"
            label="Title override"
            placeholder="Leave blank to use scraped title"
          />
        </div>
        <div class="mb-5">
          <.input
            field={@metadata_form[:synopsis]}
            type="textarea"
            label="Synopsis override"
            rows="4"
            placeholder="Leave blank to use scraped synopsis"
          />
        </div>
        <div class="flex justify-end">
          <button
            type="submit"
            class="px-4 py-2 rounded-lg text-sm font-medium transition-opacity hover:opacity-80"
            style="background-color: var(--reader-accent); color: #fff"
          >
            Save
          </button>
        </div>
      </.form>
    </section>
    """
  end

  defp operations_stub(assigns) do
    ~H"""
    <section
      class="mb-6 rounded-lg p-5"
      style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
      aria-labelledby="operations-heading"
    >
      <h2 id="operations-heading" class="text-lg font-semibold mb-2" style="color: var(--reader-fg)">
        Operations
      </h2>
      <p class="text-sm" style="color: var(--reader-fg-muted)">Coming soon.</p>
    </section>
    """
  end

  attr :series_info, :map, required: true

  defp danger_zone(assigns) do
    ~H"""
    <section
      class="mb-6 rounded-lg p-5"
      style="background-color: var(--reader-surface); border: 2px solid #fee2e2"
      aria-labelledby="danger-heading"
    >
      <h2 id="danger-heading" class="text-lg font-semibold mb-3" style="color: #991b1b">
        Danger Zone
      </h2>
      <p class="text-sm mb-4" style="color: var(--reader-fg)">
        Delete this series and all its chapters and reading progress. This cannot be undone.
      </p>
      <.link
        navigate={~p"/admin/series/#{@series_info.slug}/import"}
        class="inline-block mb-5 px-3 py-1.5 rounded text-sm font-medium transition-opacity hover:opacity-70"
        style="background-color: var(--reader-border); color: var(--reader-fg)"
      >
        + Import chapter from PDF
      </.link>
      <form id="delete-form" phx-submit="delete_series">
        <label class="block text-sm mb-1" style="color: var(--reader-fg)">
          Type <strong>{@series_info.slug}</strong> to confirm:
        </label>
        <div class="flex gap-2">
          <input
            type="text"
            name="confirm_name"
            autocomplete="off"
            class="flex-1 rounded-lg px-3 py-2 text-sm border"
            style="background-color: var(--reader-bg); color: var(--reader-fg); border-color: var(--reader-border)"
          />
          <button
            type="submit"
            class="px-4 py-2 rounded-lg text-sm font-medium transition-opacity hover:opacity-80"
            style="background-color: #dc2626; color: #fff"
          >
            Delete Series
          </button>
        </div>
      </form>
    </section>
    """
  end

  # ── Private helpers ────────────────────────────────────────────────────────

  @spec load_active_jobs(Phoenix.LiveView.Socket.t(), integer()) ::
          {list(), integer() | nil}
  defp load_active_jobs(socket, series_id) do
    if connected?(socket) do
      jobs = JobQueries.find_jobs_for_series(series_id)

      Enum.each(jobs, fn j ->
        Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{j.id}")
      end)

      entries =
        Enum.map(jobs, fn j ->
          %{id: j.id, label: job_label(j.worker), log: [], status: :running}
        end)

      selected = entries |> List.first() |> then(&(&1 && &1.id))
      {entries, selected}
    else
      {socket.assigns.active_jobs, socket.assigns.selected_job_id}
    end
  end

  @spec build_metadata_form(map()) :: Phoenix.HTML.Form.t()
  defp build_metadata_form(series_info) do
    title = series_info.title_override || series_info.title || ""
    synopsis = series_info.synopsis_override || series_info.synopsis || ""
    to_form(%{"title" => title, "synopsis" => synopsis}, as: :metadata)
  end

  @spec job_label(String.t()) :: String.t()
  defp job_label(worker) do
    worker |> String.split(".") |> List.last() |> then(&(&1 || worker))
  end

  @spec append_job_log(Phoenix.LiveView.Socket.t(), integer(), map()) ::
          Phoenix.LiveView.Socket.t()
  defp append_job_log(socket, job_id, entry) do
    jobs =
      Enum.map(socket.assigns.active_jobs, fn job ->
        if job.id == job_id do
          %{job | log: Enum.take(job.log ++ [entry], -300)}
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

  @spec remove_finished_job(Phoenix.LiveView.Socket.t(), integer()) ::
          Phoenix.LiveView.Socket.t()
  defp remove_finished_job(socket, job_id) do
    jobs = Enum.reject(socket.assigns.active_jobs, &(&1.id == job_id))

    selected =
      if socket.assigns.selected_job_id == job_id, do: nil, else: socket.assigns.selected_job_id

    socket |> assign(:active_jobs, jobs) |> assign(:selected_job_id, selected)
  end
end

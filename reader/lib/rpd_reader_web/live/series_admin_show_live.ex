defmodule RpdReaderWeb.SeriesAdminShowLive do
  @moduledoc """
  Per-series admin detail page at `/admin/series/:slug`.

  Sections: health indicators, metadata editing (title/synopsis overrides),
  chapter list with delete controls, unified chapters/volumes section,
  danger zone (delete), series-scoped job log viewer, and a configurable operations panel.
  """

  use RpdReaderWeb, :live_view

  import RpdReaderWeb.AdminComponents

  alias RpdReader.Catalog
  alias RpdReader.Catalog.Volume
  alias RpdReader.Reading
  alias RpdReader.Scrapper.ChapterRange
  alias RpdReader.Scrapper.JobQueries
  alias RpdReader.Scrapper.Workers.OperationDispatcher
  alias RpdReader.Scrapper.Workers.ScrapeSeriesPage

  @impl Phoenix.LiveView
  @spec mount(map(), map(), Phoenix.LiveView.Socket.t()) ::
          {:ok, Phoenix.LiveView.Socket.t()}
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:series_info, nil)
     |> assign(:chapters, [])
     |> assign(:volumes, [])
     |> assign(:deleting_chapter_id, nil)
     |> assign(:deleting_volume_id, nil)
     |> assign(:add_volume_form, nil)
     |> assign(:active_jobs, [])
     |> assign(:selected_job_id, nil)
     |> assign(:metadata_form, nil)
     |> assign(:op_artifact, "chapter_list")
     |> assign(:op_operation, "fetch")
     |> assign(:op_scope, "all")
     |> assign(:op_source_url, nil)
     |> assign(:op_url_mode, "saved")
     |> assign(:op_range, "")
     |> assign(:range_error, nil)
     |> assign(:op_range_chapters, nil)
     |> assign(:artifacts_with_raw, MapSet.new())}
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
        url_mode = if series_info.source_urls == [], do: "new", else: "saved"
        default_source_url = series_info.source_urls |> List.first() |> then(&(&1 && &1.url))

        {:noreply,
         socket
         |> assign(:page_title, "Admin — #{series_info.title}")
         |> assign(:series_info, series_info)
         |> assign(:chapters, Catalog.list_chapters_with_gaps(series_info.slug))
         |> assign(:volumes, Catalog.list_volumes(series_info.id))
         |> assign(:deleting_chapter_id, nil)
         |> assign(:deleting_volume_id, nil)
         |> assign(:add_volume_form, nil)
         |> assign(:active_jobs, active_jobs)
         |> assign(:selected_job_id, selected_id)
         |> assign(:metadata_form, build_metadata_form(series_info))
         |> assign(:op_url_mode, url_mode)
         |> assign(:op_source_url, default_source_url)
         |> assign(:artifacts_with_raw, JobQueries.artifacts_with_raw(series_info.id))}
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

  def handle_info({:job_state, job_id, :completed}, socket) do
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
    series = Catalog.get_series!(socket.assigns.series_info.id)

    case Catalog.create_volume(series, params) do
      {:ok, _volume} ->
        {:noreply,
         socket
         |> assign(:volumes, Catalog.list_volumes(series.id))
         |> assign(:add_volume_form, nil)
         |> put_flash(:info, "Volume created.")}

      {:error, changeset} ->
        {:noreply, assign(socket, :add_volume_form, to_form(changeset, as: :volume))}
    end
  end

  def handle_event("confirm_delete_volume", %{"volume-id" => id_str}, socket) do
    {:noreply, assign(socket, :deleting_volume_id, String.to_integer(id_str))}
  end

  def handle_event("cancel_delete_volume", _params, socket) do
    {:noreply, assign(socket, :deleting_volume_id, nil)}
  end

  def handle_event("delete_volume", %{"volume-id" => id_str}, socket) do
    volume_id = String.to_integer(id_str)

    case Catalog.delete_volume(volume_id) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(:volumes, Catalog.list_volumes(socket.assigns.series_info.id))
         |> assign(:deleting_volume_id, nil)
         |> put_flash(:info, "Volume deleted.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not delete volume.")}
    end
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
          log: JobQueries.load_job_logs(job.id),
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

  def handle_event("op_change", params, socket) do
    artifact = params["artifact"] || socket.assigns.op_artifact
    operation = params["operation"] || socket.assigns.op_operation
    scope = params["scope"] || socket.assigns.op_scope
    range = params["range"] || socket.assigns.op_range

    {url_mode, source_url} = resolve_url_state(params, socket.assigns)

    operation =
      if parse_disabled?(artifact, socket.assigns.artifacts_with_raw) and operation == "parse" do
        "fetch"
      else
        operation
      end

    {range_error, op_range_chapters} =
      if scope == "range",
        do: {socket.assigns.range_error, socket.assigns.op_range_chapters},
        else: {nil, nil}

    {:noreply,
     socket
     |> assign(:op_artifact, artifact)
     |> assign(:op_operation, operation)
     |> assign(:op_scope, scope)
     |> assign(:op_source_url, source_url)
     |> assign(:op_url_mode, url_mode)
     |> assign(:op_range, range)
     |> assign(:range_error, range_error)
     |> assign(:op_range_chapters, op_range_chapters)}
  end

  def handle_event("range_blur", params, socket) do
    value = params["range"] || ""
    max = socket.assigns.series_info.last_chapter

    {range_error, op_range_chapters} =
      case ChapterRange.parse(value, max: max) do
        {:ok, chapters} -> {nil, length(chapters)}
        {:error, msg} -> {msg, nil}
      end

    {:noreply,
     socket
     |> assign(:op_range, value)
     |> assign(:range_error, range_error)
     |> assign(:op_range_chapters, op_range_chapters)}
  end

  def handle_event("run_operation", _params, socket) do
    series_info = socket.assigns.series_info

    chapter_numbers =
      if socket.assigns.op_scope == "range" do
        case ChapterRange.parse(socket.assigns.op_range, max: series_info.last_chapter) do
          {:ok, nums} -> nums
          _ -> []
        end
      else
        nil
      end

    args = %{
      "series_id" => series_info.id,
      "artifact" => socket.assigns.op_artifact,
      "operation" => socket.assigns.op_operation,
      "scope" => socket.assigns.op_scope,
      "source_url" => socket.assigns.op_source_url,
      "chapter_numbers" => chapter_numbers
    }

    {:ok, job} = OperationDispatcher.new(args) |> Oban.insert()

    if connected?(socket) do
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{job.id}")
    end

    job_entry = %{
      id: job.id,
      label: job_label("OperationDispatcher"),
      log: JobQueries.load_job_logs(job.id),
      status: :running
    }

    selected = socket.assigns.selected_job_id || job.id

    {:noreply,
     socket
     |> assign(:active_jobs, [job_entry | socket.assigns.active_jobs])
     |> assign(:selected_job_id, selected)
     |> put_flash(:info, "Operation dispatched.")}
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
          <.operations_panel
            series_info={@series_info}
            op_artifact={@op_artifact}
            op_operation={@op_operation}
            op_scope={@op_scope}
            op_source_url={@op_source_url}
            op_url_mode={@op_url_mode}
            op_range={@op_range}
            range_error={@range_error}
            op_range_chapters={@op_range_chapters}
            artifacts_with_raw={@artifacts_with_raw}
          />

          <.unified_chapters_section
            chapters={@chapters}
            volumes={@volumes}
            series_info={@series_info}
            deleting_chapter_id={@deleting_chapter_id}
            deleting_volume_id={@deleting_volume_id}
            add_volume_form={@add_volume_form}
          />
          <.danger_zone series_info={@series_info} />
        <% end %>
      </div>
    </div>
    """
  end

  # ── Function components ────────────────────────────────────────────────────

  attr :chapters, :list, required: true
  attr :volumes, :list, required: true
  attr :series_info, :map, required: true
  attr :deleting_chapter_id, :integer, default: nil
  attr :deleting_volume_id, :integer, default: nil
  attr :add_volume_form, :any, default: nil

  defp unified_chapters_section(assigns) do
    ~H"""
    <%= if @series_info.format == "flat" do %>
      <.flat_chapters_details chapters={@chapters} deleting_chapter_id={@deleting_chapter_id} />
    <% else %>
      <.volumed_chapters_details
        chapters={@chapters}
        volumes={@volumes}
        deleting_chapter_id={@deleting_chapter_id}
        deleting_volume_id={@deleting_volume_id}
        add_volume_form={@add_volume_form}
      />
    <% end %>
    """
  end

  attr :chapters, :list, required: true
  attr :deleting_chapter_id, :integer, default: nil

  defp flat_chapters_details(assigns) do
    real_count = Enum.count(assigns.chapters, &(not Map.get(&1, :missing, false)))

    assign(assigns, :real_count, real_count)
    |> then(fn assigns ->
      ~H"""
      <section
        class="mb-6 rounded-lg p-5"
        style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
        aria-labelledby="chapters-heading"
      >
        <details>
          <summary
            id="chapters-heading"
            class="text-lg font-semibold cursor-pointer"
            style="color: var(--reader-fg)"
          >
            {@real_count} Chapters
          </summary>
          <div class="mt-4">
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
          </div>
        </details>
      </section>
      """
    end)
  end

  attr :chapters, :list, required: true
  attr :volumes, :list, required: true
  attr :deleting_chapter_id, :integer, default: nil
  attr :deleting_volume_id, :integer, default: nil
  attr :add_volume_form, :any, default: nil

  defp volumed_chapters_details(assigns) do
    total = length(assigns.chapters)

    assign(assigns, :total_chapter_count, total)
    |> then(fn assigns ->
      ~H"""
      <section
        class="mb-6 rounded-lg p-5"
        style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
        aria-labelledby="volumes-heading"
      >
        <details>
          <summary
            id="volumes-heading"
            class="text-lg font-semibold cursor-pointer"
            style="color: var(--reader-fg)"
          >
            {length(@volumes)} Volumes ({@total_chapter_count} chapters)
          </summary>
          <div class="mt-4">
            <% chapters_by_volume = Enum.group_by(@chapters, & &1.volume_number) %>
            <%= for vol <- @volumes do %>
              <% vol_chapters = Map.get(chapters_by_volume, vol.number, []) %>
              <.volume_details
                vol={vol}
                vol_chapters={vol_chapters}
                deleting_chapter_id={@deleting_chapter_id}
                deleting_volume_id={@deleting_volume_id}
              />
            <% end %>
            <.add_volume_form_section add_volume_form={@add_volume_form} />
          </div>
        </details>
      </section>
      """
    end)
  end

  attr :vol, :map, required: true
  attr :vol_chapters, :list, required: true
  attr :deleting_chapter_id, :integer, default: nil
  attr :deleting_volume_id, :integer, default: nil

  defp volume_details(assigns) do
    ~H"""
    <details class="mb-3">
      <summary class="cursor-pointer text-sm font-medium py-2" style="color: var(--reader-fg)">
        Vol. {@vol.number}{if @vol.title, do: " — #{@vol.title}"} ({length(@vol_chapters)} chapters)
      </summary>
      <div class="mt-2 ml-4">
        <%= for chapter <- @vol_chapters do %>
          <%= cond do %>
            <% @deleting_chapter_id == chapter.id -> %>
              <.admin_chapter_delete_confirm_row chapter={chapter} />
            <% true -> %>
              <.admin_chapter_row chapter={chapter} />
          <% end %>
        <% end %>
        <div class="mt-3 pt-3" style="border-top: 1px solid var(--reader-border)">
          <%= if @deleting_volume_id == @vol.id do %>
            <div class="flex items-center gap-3">
              <span class="text-sm flex-1" style="color: var(--reader-fg)">
                Delete Vol. {@vol.number} and all its chapters? This cannot be undone.
              </span>
              <button
                phx-click="cancel_delete_volume"
                class="px-3 py-1.5 rounded text-xs font-medium transition-opacity hover:opacity-70"
                style="background-color: var(--reader-surface); color: var(--reader-fg); border: 1px solid var(--reader-border)"
              >
                Cancel
              </button>
              <button
                phx-click="delete_volume"
                phx-value-volume-id={@vol.id}
                class="px-3 py-1.5 rounded text-xs font-medium transition-opacity hover:opacity-70"
                style="background-color: #fca5a5; color: #7f1d1d"
              >
                Delete
              </button>
            </div>
          <% else %>
            <button
              phx-click="confirm_delete_volume"
              phx-value-volume-id={@vol.id}
              class="text-xs px-3 py-1.5 rounded transition-opacity hover:opacity-70"
              style="background-color: #fee2e2; color: #991b1b"
            >
              Delete Volume
            </button>
          <% end %>
        </div>
      </div>
    </details>
    """
  end

  attr :add_volume_form, :any, default: nil

  defp add_volume_form_section(assigns) do
    ~H"""
    <div class="mt-4 pt-4" style="border-top: 1px solid var(--reader-border)">
      <%= if @add_volume_form do %>
        <.form for={@add_volume_form} id="add-volume-form" phx-submit="create_volume">
          <div class="flex items-end gap-3">
            <div class="flex-1">
              <.input field={@add_volume_form[:number]} type="number" label="Volume number" min="1" />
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
      <% else %>
        <button
          phx-click="open_add_volume"
          class="text-xs px-3 py-1.5 rounded transition-opacity hover:opacity-80"
          style="background-color: var(--reader-accent); color: #fff"
        >
          + Add Volume
        </button>
      <% end %>
    </div>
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

  attr :series_info, :map, required: true
  attr :op_artifact, :string, required: true
  attr :op_operation, :string, required: true
  attr :op_scope, :string, required: true
  attr :op_source_url, :string, default: nil
  attr :op_url_mode, :string, required: true
  attr :op_range, :string, required: true
  attr :range_error, :string, default: nil
  attr :op_range_chapters, :integer, default: nil
  attr :artifacts_with_raw, :any, required: true

  defp operations_panel(assigns) do
    ~H"""
    <section
      class="mb-6 rounded-lg p-5"
      style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
      aria-labelledby="operations-heading"
    >
      <h2 id="operations-heading" class="text-lg font-semibold mb-4" style="color: var(--reader-fg)">
        Operations
      </h2>
      <form id="operations-form" phx-change="op_change" phx-submit="run_operation">
        <%!-- Artifact --%>
        <fieldset class="mb-4">
          <legend
            class="text-xs font-semibold uppercase tracking-wider mb-2"
            style="color: var(--reader-fg-muted)"
          >
            Artifact
          </legend>
          <div class="flex flex-wrap gap-2">
            <%= for {label, value} <- [
                  {"Chapter list", "chapter_list"},
                  {"Series meta", "series_meta"},
                  {"Cover", "cover"},
                  {"Chapters", "chapters"}
                ] do %>
              <label
                class={[
                  "flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-sm cursor-pointer transition-colors",
                  if(@op_artifact == value,
                    do: "font-medium",
                    else: "opacity-60 hover:opacity-90"
                  )
                ]}
                style={
                  if(@op_artifact == value,
                    do: "background-color: var(--reader-border); color: var(--reader-fg)",
                    else: "color: var(--reader-fg)"
                  )
                }
              >
                <input
                  type="radio"
                  name="artifact"
                  value={value}
                  checked={@op_artifact == value}
                  class="sr-only"
                /> {label}
              </label>
            <% end %>
          </div>
        </fieldset>
        <%!-- Operation --%>
        <fieldset class="mb-4">
          <legend
            class="text-xs font-semibold uppercase tracking-wider mb-2"
            style="color: var(--reader-fg-muted)"
          >
            Operation
          </legend>
          <div class="flex flex-wrap gap-2">
            <%= for {label, value} <- [{"Fetch", "fetch"}, {"Parse", "parse"}, {"Full", "full"}] do %>
              <% is_disabled = value == "parse" and parse_disabled?(@op_artifact, @artifacts_with_raw) %>
              <label
                class={[
                  "flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-sm transition-colors",
                  if(is_disabled,
                    do: "opacity-30 cursor-not-allowed",
                    else: "cursor-pointer"
                  ),
                  if(@op_operation == value and not is_disabled,
                    do: "font-medium",
                    else: "opacity-60 hover:opacity-90"
                  )
                ]}
                style={
                  if(@op_operation == value and not is_disabled,
                    do: "background-color: var(--reader-border); color: var(--reader-fg)",
                    else: "color: var(--reader-fg)"
                  )
                }
              >
                <input
                  type="radio"
                  name="operation"
                  value={value}
                  checked={@op_operation == value}
                  disabled={is_disabled}
                  class="sr-only"
                /> {label}
              </label>
            <% end %>
          </div>
        </fieldset>
        <%!-- Scope --%>
        <fieldset class="mb-4">
          <legend
            class="text-xs font-semibold uppercase tracking-wider mb-2"
            style="color: var(--reader-fg-muted)"
          >
            Scope
          </legend>
          <div class="flex flex-wrap gap-2">
            <%= for {label, value} <- [
                  {"All", "all"},
                  {missing_label(@op_operation), "missing"},
                  {"Range", "range"}
                ] do %>
              <label
                class={[
                  "flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-sm cursor-pointer transition-colors",
                  if(@op_scope == value,
                    do: "font-medium",
                    else: "opacity-60 hover:opacity-90"
                  )
                ]}
                style={
                  if(@op_scope == value,
                    do: "background-color: var(--reader-border); color: var(--reader-fg)",
                    else: "color: var(--reader-fg)"
                  )
                }
              >
                <input
                  type="radio"
                  name="scope"
                  value={value}
                  checked={@op_scope == value}
                  class="sr-only"
                /> {label}
              </label>
            <% end %>
          </div>
        </fieldset>
        <%!-- Range input --%>
        <%= if @op_scope == "range" do %>
          <div class="mb-4">
            <input
              id="range-input"
              type="text"
              name="range"
              value={@op_range}
              phx-debounce="blur"
              phx-blur="range_blur"
              placeholder="e.g. 1-10, 15, 20-25"
              class="w-full px-3 py-2 rounded-lg text-sm border"
              style="background-color: var(--reader-bg); color: var(--reader-fg); border-color: var(--reader-border)"
            />
            <%= cond do %>
              <% @range_error != nil -> %>
                <p id="range-error" class="mt-1 text-xs" style="color: #dc2626">{@range_error}</p>
              <% @op_range_chapters != nil -> %>
                <p id="range-feedback" class="mt-1 text-xs" style="color: var(--reader-fg-muted)">
                  {@op_range_chapters} chapters
                </p>
              <% true -> %>
            <% end %>
          </div>
        <% end %>
        <%!-- Source URL section (fetch/full only) --%>
        <%= if @op_operation in ["fetch", "full"] do %>
          <div class="mb-4">
            <label
              class="block text-xs font-semibold uppercase tracking-wider mb-2"
              style="color: var(--reader-fg-muted)"
            >
              Source URL
            </label>
            <%= if @series_info.source_urls != [] do %>
              <%!-- Toggle --%>
              <div id="url-mode-toggle" class="flex gap-3 mb-3">
                <label
                  class={[
                    "flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-sm cursor-pointer transition-colors",
                    if(@op_url_mode == "saved",
                      do: "font-medium",
                      else: "opacity-60 hover:opacity-90"
                    )
                  ]}
                  style={
                    if(@op_url_mode == "saved",
                      do: "background-color: var(--reader-border); color: var(--reader-fg)",
                      else: "color: var(--reader-fg)"
                    )
                  }
                >
                  <input
                    type="radio"
                    name="url_mode"
                    value="saved"
                    checked={@op_url_mode == "saved"}
                    class="sr-only"
                  /> Use saved URL
                </label>
                <label
                  class={[
                    "flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-sm cursor-pointer transition-colors",
                    if(@op_url_mode == "new",
                      do: "font-medium",
                      else: "opacity-60 hover:opacity-90"
                    )
                  ]}
                  style={
                    if(@op_url_mode == "new",
                      do: "background-color: var(--reader-border); color: var(--reader-fg)",
                      else: "color: var(--reader-fg)"
                    )
                  }
                >
                  <input
                    type="radio"
                    name="url_mode"
                    value="new"
                    checked={@op_url_mode == "new"}
                    class="sr-only"
                  /> Enter new URL
                </label>
              </div>
              <%= if @op_url_mode == "saved" do %>
                <select
                  id="source-url-select"
                  name="source_url"
                  class="w-full px-3 py-2 rounded-lg text-sm border"
                  style="background-color: var(--reader-bg); color: var(--reader-fg); border-color: var(--reader-border)"
                >
                  <%= for src <- @series_info.source_urls do %>
                    <option value={src.url} selected={@op_source_url == src.url}>{src.url}</option>
                  <% end %>
                </select>
              <% else %>
                <input
                  id="source-url-input"
                  type="text"
                  name="source_url"
                  value={@op_source_url || ""}
                  placeholder="https://..."
                  class="w-full px-3 py-2 rounded-lg text-sm border"
                  style="background-color: var(--reader-bg); color: var(--reader-fg); border-color: var(--reader-border)"
                />
              <% end %>
            <% else %>
              <%!-- No saved URLs --%>
              <p class="text-xs mb-2" style="color: var(--reader-fg-muted)">
                No URL saved for this series.
              </p>
              <input
                id="source-url-input"
                type="text"
                name="source_url"
                value={@op_source_url || ""}
                placeholder="https://..."
                class="w-full px-3 py-2 rounded-lg text-sm border"
                style="background-color: var(--reader-bg); color: var(--reader-fg); border-color: var(--reader-border)"
              />
            <% end %>
          </div>
        <% end %>
        <%!-- Run button --%>
        <div class="flex flex-col items-end gap-1">
          <button
            id="run-operation-btn"
            type="submit"
            disabled={run_disabled?(@op_scope, @range_error, {@op_operation, @op_source_url})}
            class="px-4 py-2 rounded-lg text-sm font-medium transition-opacity hover:opacity-80 disabled:opacity-30 disabled:cursor-not-allowed"
            style="background-color: var(--reader-accent); color: #fff"
          >
            Run
          </button>
          <%= if url_hint_needed?(@op_operation, @op_source_url) do %>
            <p id="run-url-hint" class="text-xs" style="color: #dc2626">
              A source URL is required.
            </p>
          <% end %>
        </div>
      </form>
      <div class="mt-3 flex justify-end">
        <.link
          navigate={~p"/admin/series/#{@series_info.slug}/import"}
          class="text-xs transition-opacity hover:opacity-70"
          style="color: var(--reader-fg-muted)"
        >
          + Import chapter from PDF
        </.link>
      </div>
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

  # ── Operations helpers ─────────────────────────────────────────────────────

  @spec parse_disabled?(String.t(), MapSet.t()) :: boolean()
  defp parse_disabled?("cover", _artifacts_with_raw), do: true

  defp parse_disabled?(artifact, artifacts_with_raw),
    do: not MapSet.member?(artifacts_with_raw, artifact)

  @spec missing_label(String.t()) :: String.t()
  defp missing_label("fetch"), do: "without raw data"
  defp missing_label(_operation), do: "not in catalog"

  @spec run_disabled?(String.t(), String.t() | nil, {String.t(), String.t() | nil}) :: boolean()
  defp run_disabled?(scope, range_error, {operation, source_url}) do
    url_missing? = operation in ["fetch", "full"] and (is_nil(source_url) or source_url == "")
    range_issue? = scope == "range" and not is_nil(range_error)
    url_missing? or range_issue?
  end

  @spec url_hint_needed?(String.t(), String.t() | nil) :: boolean()
  defp url_hint_needed?(operation, source_url) do
    operation in ["fetch", "full"] and (is_nil(source_url) or source_url == "")
  end

  @spec resolve_url_state(map(), map()) :: {String.t(), String.t() | nil}
  defp resolve_url_state(params, assigns) do
    new_mode = params["url_mode"]
    current_mode = assigns.op_url_mode

    cond do
      new_mode == "saved" and new_mode != current_mode ->
        first_url = assigns.series_info.source_urls |> List.first() |> then(&(&1 && &1.url))
        {"saved", first_url}

      new_mode == "new" and new_mode != current_mode ->
        {"new", nil}

      true ->
        source_url = params["source_url"] || assigns.op_source_url
        {current_mode, source_url}
    end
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
          %{
            id: j.id,
            label: job_label(j.worker),
            log: JobQueries.load_job_logs(j.id),
            status: :running
          }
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

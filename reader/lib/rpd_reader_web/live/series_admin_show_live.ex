defmodule RpdReaderWeb.SeriesAdminShowLive do
  @moduledoc """
  Per-series admin detail page at `/admin/series/:slug`.

  Sections: health indicators, metadata editing (title/synopsis overrides),
  volumes management, danger zone (delete), series-scoped job log viewer,
  and an operations stub.
  """

  use RpdReaderWeb, :live_view

  import RpdReaderWeb.AdminComponents

  alias RpdReader.Catalog
  alias RpdReader.Catalog.Volume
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
     |> assign(:volumes, [])
     |> assign(:active_jobs, [])
     |> assign(:selected_job_id, nil)
     |> assign(:metadata_form, nil)
     |> assign(:add_volume_form, nil)}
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

        volumes =
          if series_info.format == "volumed", do: Catalog.list_volumes(series_info.id), else: []

        meta = Catalog.read_meta(slug)
        metadata_form = build_metadata_form(meta, series_info)

        {:noreply,
         socket
         |> assign(:page_title, "Admin — #{series_info.title}")
         |> assign(:series_info, series_info)
         |> assign(:volumes, volumes)
         |> assign(:active_jobs, active_jobs)
         |> assign(:selected_job_id, selected_id)
         |> assign(:metadata_form, metadata_form)
         |> assign(:add_volume_form, nil)}
    end
  end

  @impl Phoenix.LiveView
  @spec handle_info(term(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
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
        meta = Catalog.read_meta(slug)
        form = build_metadata_form(meta, series_info)

        {:noreply,
         socket
         |> assign(:series_info, series_info)
         |> assign(:metadata_form, form)
         |> put_flash(:info, "Series metadata updated.")}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, "Failed to save: #{inspect(reason)}")}
    end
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
        volumes = Catalog.list_volumes(series.id)

        {:noreply,
         socket
         |> assign(:volumes, volumes)
         |> assign(:add_volume_form, nil)
         |> put_flash(:info, "Volume created.")}

      {:error, changeset} ->
        {:noreply, assign(socket, :add_volume_form, to_form(changeset, as: :volume))}
    end
  end

  def handle_event("delete_volume", %{"id" => id_str}, socket) do
    id = String.to_integer(id_str)

    case Catalog.delete_volume(id) do
      {:ok, _} ->
        volumes = Catalog.list_volumes(socket.assigns.series_info.id)
        {:noreply, assign(socket, :volumes, volumes) |> put_flash(:info, "Volume deleted.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not delete volume.")}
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

        job_entry = %{id: job.id, label: job_label("ScrapeSeriesPage"), log: [], status: :running}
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

        <%!-- Header --%>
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
          <%!-- Log viewer --%>
          <%= if @active_jobs != [] do %>
            <.job_log_viewer active_jobs={@active_jobs} selected_job_id={@selected_job_id} />
          <% end %>

          <%!-- Health section --%>
          <.health_section series_info={@series_info} />

          <%!-- Metadata section --%>
          <.metadata_section metadata_form={@metadata_form} />

          <%!-- Volumes section --%>
          <%= if @series_info.format == "volumed" do %>
            <.volumes_section volumes={@volumes} add_volume_form={@add_volume_form} />
          <% end %>

          <%!-- Operations stub --%>
          <.operations_stub />

          <%!-- Danger zone --%>
          <.danger_zone series_info={@series_info} />
        <% end %>
      </div>
    </div>
    """
  end

  # ── Function components ────────────────────────────────────────────────────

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
    bg =
      case assigns.color do
        "red" -> "background-color: #fee2e2; color: #991b1b"
        "yellow" -> "background-color: #fef9c3; color: #854d0e"
        "orange" -> "background-color: #ffedd5; color: #c2410c"
        _ -> "background-color: var(--reader-border); color: var(--reader-fg)"
      end

    assigns = assign(assigns, :bg, bg)

    ~H"""
    <div class="flex flex-col items-center px-4 py-2 rounded-lg" style={@bg}>
      <dt class="text-xs font-medium">{@label}</dt>
      <dd class="text-2xl font-bold">{@value}</dd>
    </div>
    """
  end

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

  attr :volumes, :list, required: true
  attr :add_volume_form, :any, required: true

  defp volumes_section(assigns) do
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
          <.form for={@add_volume_form} id="add-volume-form" phx-submit="create_volume">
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
      <.log_viewer id="series-job-log" log={@selected_log} status={@selected_status} />
    </div>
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

  @spec build_metadata_form(map(), map()) :: Phoenix.HTML.Form.t()
  defp build_metadata_form(meta, series_info) do
    title = meta["title_override"] || meta["title"] || series_info.title || ""
    synopsis = meta["synopsis_override"] || meta["synopsis"] || ""
    to_form(%{"title" => title, "synopsis" => synopsis}, as: :metadata)
  end

  @spec job_label(String.t()) :: String.t()
  defp job_label(worker) do
    worker
    |> String.split(".")
    |> List.last()
    |> then(&(&1 || worker))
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

  @spec remove_finished_job(Phoenix.LiveView.Socket.t(), integer()) ::
          Phoenix.LiveView.Socket.t()
  defp remove_finished_job(socket, job_id) do
    jobs = Enum.reject(socket.assigns.active_jobs, &(&1.id == job_id))

    selected =
      if socket.assigns.selected_job_id == job_id, do: nil, else: socket.assigns.selected_job_id

    socket |> assign(:active_jobs, jobs) |> assign(:selected_job_id, selected)
  end
end

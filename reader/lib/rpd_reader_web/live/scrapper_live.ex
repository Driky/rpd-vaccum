defmodule RpdReaderWeb.ScrapperLive do
  @moduledoc """
  Dedicated page for managing series scraping.

  Displays all scraped series with their metadata (cover, title, synopsis,
  chapter count, raw data health) and allows triggering a new scrape by
  submitting a series URL.

  Scraping is handled entirely by Oban workers via `ScrapeSeriesPage`. After
  dispatch, the view subscribes to PubSub on `"scrape:job:<id>"` to stream
  live log and status events. When the user reloads with `?job_id=<id>` in
  the URL, existing log rows are loaded from `scrape_job_logs` for rehydration.
  """

  use RpdReaderWeb, :live_view

  import Ecto.Query, warn: false

  alias RpdReader.Catalog
  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.{ScrapeParsedResult, ScrapeRawResult}
  alias RpdReader.Scrapper.Workers.{FetchChapterContent, ScrapeSeriesPage}

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Scrapper")
     |> assign(:series, Catalog.list_series())
     |> assign(:form, to_form(%{"url" => ""}, as: :scrape))
     |> assign(:scrape_status, :idle)
     |> assign(:scrape_log, [])
     |> assign(:coordinator_job_id, nil)
     |> assign(:expanded_series_slug, nil)}
  end

  @impl Phoenix.LiveView
  def handle_params(%{"job_id" => job_id_str}, _uri, socket) do
    coordinator_job_id = String.to_integer(job_id_str)

    if connected?(socket) do
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{coordinator_job_id}")
    end

    logs = load_job_logs(coordinator_job_id)
    status = if pipeline_active?(coordinator_job_id), do: :running, else: :idle

    {:noreply,
     socket
     |> assign(:coordinator_job_id, coordinator_job_id)
     |> assign(:scrape_log, logs)
     |> assign(:scrape_status, status)}
  end

  def handle_params(_params, _uri, socket) do
    {:noreply, socket}
  end

  @impl Phoenix.LiveView
  def handle_event("scrape", %{"scrape" => %{"url" => url}}, socket) do
    url = String.trim(url)

    if url == "" do
      {:noreply, put_flash(socket, :error, "Please enter a series URL")}
    else
      slug = extract_slug(url)

      {:ok, job} =
        ScrapeSeriesPage.new(%{
          "series_url" => url,
          "slug_override" => slug
        })
        |> Oban.insert()

      # Do NOT subscribe here — push_patch triggers handle_params which subscribes exactly once
      {:noreply,
       socket
       |> assign(:scrape_status, :running)
       |> assign(:scrape_log, [])
       |> assign(:coordinator_job_id, job.id)
       |> assign(:form, to_form(%{"url" => url}, as: :scrape))
       |> push_patch(to: ~p"/scrapper?job_id=#{job.id}")}
    end
  end

  @impl Phoenix.LiveView
  def handle_event("toggle_series", %{"slug" => slug}, socket) do
    expanded =
      if socket.assigns.expanded_series_slug == slug, do: nil, else: slug

    {:noreply, assign(socket, :expanded_series_slug, expanded)}
  end

  @impl Phoenix.LiveView
  def handle_event("rescrape", %{"url" => url, "slug" => slug}, socket) do
    {:ok, job} =
      ScrapeSeriesPage.new(%{
        "series_url" => url,
        "slug_override" => slug
      })
      |> Oban.insert()

    # Do NOT subscribe here — push_patch triggers handle_params which subscribes exactly once
    {:noreply,
     socket
     |> assign(:scrape_status, :running)
     |> assign(:scrape_log, [])
     |> assign(:coordinator_job_id, job.id)
     |> push_patch(to: ~p"/scrapper?job_id=#{job.id}")}
  end

  @impl Phoenix.LiveView
  def handle_event("scrape_with_new_url", %{"url" => url, "slug" => slug}, socket) do
    url = String.trim(url)

    if url == "" do
      {:noreply, put_flash(socket, :error, "URL cannot be empty")}
    else
      {:ok, job} =
        ScrapeSeriesPage.new(%{
          "series_url" => url,
          "slug_override" => slug
        })
        |> Oban.insert()

      # Do NOT subscribe here — push_patch triggers handle_params which subscribes exactly once
      {:noreply,
       socket
       |> assign(:scrape_status, :running)
       |> assign(:scrape_log, [])
       |> assign(:coordinator_job_id, job.id)
       |> push_patch(to: ~p"/scrapper?job_id=#{job.id}")}
    end
  end

  @impl Phoenix.LiveView
  def handle_event("fetch_missing_raw", %{"series-id" => series_id_str}, socket) do
    series_id = String.to_integer(series_id_str)

    socket =
      case find_missing_raw_chapters(series_id) do
        {:nothing_missing} ->
          put_flash(socket, :info, "No chapters missing raw data")

        {:no_chapter_list, count} ->
          put_flash(
            socket,
            :error,
            "#{count} chapter#{if count != 1, do: "s", else: ""} need raw data " <>
              "but no chapter list found — scrape this series first to enable raw fetch"
          )

        {:ok, job_args} ->
          Enum.each(job_args, fn args -> FetchChapterContent.new(args) |> Oban.insert() end)
          put_flash(socket, :info, "Enqueued #{length(job_args)} fetch job(s)")
      end

    {:noreply, socket}
  end

  # PubSub: log event from a scrape worker (coordinator or any child)
  @impl Phoenix.LiveView
  def handle_info({:scrape_log, _job_id, %{message: message}}, socket) do
    {:noreply, append_log(socket, message)}
  end

  # PubSub: job state change (coordinator or any child).
  # Re-checks pipeline_active? on every event so that intermediate child
  # completions don't prematurely flip the status while the pipeline is still
  # running. Only transitions to a terminal status once all descendants are done.
  def handle_info({:job_state, _job_id, _state}, socket) do
    coordinator_job_id = socket.assigns.coordinator_job_id

    new_status =
      if pipeline_active?(coordinator_job_id) do
        :running
      else
        case pipeline_final_state(coordinator_job_id) do
          :ok ->
            {:done, :ok, "Scraping completed."}

          :partial ->
            {:done, :partial, "Scraping partially completed — some jobs were discarded."}

          :error ->
            {:done, :error, "Scraping failed (coordinator discarded)."}
        end
      end

    updated =
      if new_status != socket.assigns.scrape_status do
        socket
        |> assign(:scrape_status, new_status)
        |> assign(:series, Catalog.list_series())
      else
        socket
      end

    {:noreply, updated}
  end

  # Ignore unrelated messages
  def handle_info(_msg, socket), do: {:noreply, socket}

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div class="min-h-screen" style="background-color: var(--reader-bg)">
      <div class="max-w-3xl mx-auto px-4 py-12">
        <%!-- Flash messages --%>
        <%= if Phoenix.Flash.get(@flash, :error) do %>
          <div
            class="mb-4 rounded-lg px-4 py-3 text-sm"
            style="background-color: #fee2e2; color: #991b1b"
            role="alert"
          >
            {Phoenix.Flash.get(@flash, :error)}
          </div>
        <% end %>
        <%= if Phoenix.Flash.get(@flash, :info) do %>
          <div
            class="mb-4 rounded-lg px-4 py-3 text-sm"
            style="background-color: #dcfce7; color: #166534"
            role="alert"
          >
            {Phoenix.Flash.get(@flash, :info)}
          </div>
        <% end %>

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
            <h1 class="text-3xl font-bold" style="color: var(--reader-fg)">Scrapper</h1>
          </div>
          <div class="flex items-center gap-4">
            <.link
              navigate={~p"/jobs"}
              class="text-sm hover:underline"
              style="color: var(--reader-fg-muted)"
            >
              Jobs
            </.link>
            <.link
              href={~p"/users/log-out"}
              method="delete"
              class="text-sm hover:underline"
              style="color: var(--reader-fg-muted)"
            >
              Log out
            </.link>
          </div>
        </div>

        <%!-- Scrape form --%>
        <div
          class="rounded-lg p-6 mb-8"
          style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
        >
          <h2 class="text-lg font-semibold mb-4" style="color: var(--reader-fg)">
            Add or update a series
          </h2>
          <.form for={@form} id="scrape-form" phx-submit="scrape">
            <div class="flex gap-3">
              <input
                id={@form[:url].id}
                name={@form[:url].name}
                type="url"
                value={@form[:url].value}
                placeholder="https://…/series/series-slug"
                disabled={@scrape_status == :running}
                class="flex-1 rounded-lg px-3 py-2 text-sm border"
                style="background-color: var(--reader-bg); color: var(--reader-fg); border-color: var(--reader-border); outline-color: var(--reader-accent)"
              />
              <button
                type="submit"
                disabled={@scrape_status == :running}
                class="px-4 py-2 rounded-lg text-sm font-medium transition-opacity hover:opacity-80 disabled:opacity-50"
                style="background-color: var(--reader-accent); color: #fff"
              >
                <%= if @scrape_status == :running do %>
                  Scraping…
                <% else %>
                  Scrape
                <% end %>
              </button>
            </div>
          </.form>

          <%!-- Live log — visible during scraping and after --%>
          <%= if @scrape_log != [] or @scrape_status == :running do %>
            <div
              id="scrape-log"
              class="mt-4 rounded-lg p-3 overflow-y-auto text-xs font-mono"
              style="background-color: var(--reader-bg); color: var(--reader-fg-muted); max-height: 16rem"
              phx-hook=".ScrollBottom"
              phx-update="replace"
            >
              <%= for line <- @scrape_log do %>
                <div>{line}</div>
              <% end %>
              <%= if @scrape_status == :running do %>
                <div class="animate-pulse" style="color: var(--reader-accent)">▌</div>
              <% end %>
            </div>
            <script :type={Phoenix.LiveView.ColocatedHook} name=".ScrollBottom">
              export default {
                updated() { this.el.scrollTop = this.el.scrollHeight; }
              }
            </script>
          <% end %>

          <%!-- Status banner — shown after completion --%>
          <%= case @scrape_status do %>
            <% :idle -> %>
            <% :running -> %>
            <% {:done, :ok, msg} -> %>
              <div
                class="mt-3 rounded-lg px-4 py-3 text-sm"
                style="background-color: #dcfce7; color: #166534"
              >
                {msg}
              </div>
            <% {:done, :partial, msg} -> %>
              <div
                class="mt-3 rounded-lg px-4 py-3 text-sm"
                style="background-color: #fef3c7; color: #92400e"
              >
                {msg}
              </div>
            <% {:done, :error, msg} -> %>
              <div
                class="mt-3 rounded-lg px-4 py-3 text-sm"
                style="background-color: #fee2e2; color: #991b1b"
              >
                {msg}
              </div>
          <% end %>
        </div>

        <%!-- Series list --%>
        <h2 class="text-xl font-semibold mb-4" style="color: var(--reader-fg)">
          Scraped series ({length(@series)})
        </h2>

        <%= if @series == [] do %>
          <div
            class="rounded-lg p-8 text-center"
            style="background-color: var(--reader-surface); color: var(--reader-fg-muted)"
          >
            <p class="text-lg">No series yet.</p>
            <p class="text-sm mt-2">Paste a URL above to scrape your first series.</p>
          </div>
        <% else %>
          <div class="grid gap-3">
            <%= for s <- @series do %>
              <div
                class="rounded-lg"
                style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
              >
                <%!-- Card row — click to toggle --%>
                <button
                  class="flex items-center gap-4 w-full p-4 text-left"
                  phx-click="toggle_series"
                  phx-value-slug={s.slug}
                  aria-expanded={to_string(@expanded_series_slug == s.slug)}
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
                    <span class="font-semibold" style="color: var(--reader-fg)">{s.title}</span>
                    <p class="text-sm mt-0.5" style="color: var(--reader-fg-muted)">
                      {s.chapter_count} chapter{if s.chapter_count != 1, do: "s", else: ""}
                      <%= if s.last_chapter do %>
                        · last ch. {s.last_chapter}
                      <% end %>
                    </p>
                    <%!-- Raw data health indicator --%>
                    <%= if s.missing_raw_count > 0 do %>
                      <p class="text-xs mt-0.5" style="color: #b45309">
                        {s.missing_raw_count} chapter{if s.missing_raw_count != 1,
                          do: "s",
                          else: ""} without raw data
                      </p>
                    <% end %>
                    <%!-- Genre tags --%>
                    <%= if s.genres != [] do %>
                      <div class="flex flex-wrap gap-1 mt-1">
                        <%= for g <- s.genres do %>
                          <span
                            class="text-xs px-1.5 py-0.5 rounded"
                            style="background-color: var(--reader-border); color: var(--reader-fg-muted)"
                          >
                            {g.name}
                          </span>
                        <% end %>
                      </div>
                    <% end %>
                  </div>

                  <span class="text-xs" style="color: var(--reader-fg-muted)">
                    {if @expanded_series_slug == s.slug, do: "▲", else: "▼"}
                  </span>
                </button>

                <%!-- Fetch missing raw — always visible when chapters lack raw data --%>
                <%= if s.missing_raw_count > 0 do %>
                  <div
                    class="border-t px-4 py-2"
                    style="border-color: var(--reader-border)"
                  >
                    <button
                      phx-click="fetch_missing_raw"
                      phx-value-series-id={s.id}
                      disabled={@scrape_status == :running}
                      class="text-xs px-3 py-1.5 rounded disabled:opacity-50"
                      style="background-color: #fef3c7; color: #92400e; border: 1px solid #fde68a"
                    >
                      ↓ Fetch missing raw ({s.missing_raw_count})
                    </button>
                  </div>
                <% end %>

                <%!-- Inline controls — visible when expanded --%>
                <%= if @expanded_series_slug == s.slug do %>
                  <div
                    class="border-t px-4 pb-4 pt-3 flex flex-col gap-3"
                    style="border-color: var(--reader-border)"
                  >
                    <%!-- Rescrape buttons — one per saved URL --%>
                    <%= for src <- s.source_urls do %>
                      <button
                        phx-click="rescrape"
                        phx-value-url={src.url}
                        phx-value-slug={s.slug}
                        disabled={@scrape_status == :running}
                        class="text-sm px-3 py-1.5 rounded text-left disabled:opacity-50"
                        style="background-color: var(--reader-border); color: var(--reader-fg)"
                      >
                        ↺ {URI.parse(src.url).host}
                      </button>
                    <% end %>

                    <%!-- Re-parse button — disabled when no raw data --%>
                    <% re_parse_enabled =
                      s.chapter_count > 0 and s.missing_raw_count < s.chapter_count %>
                    <button
                      disabled={not re_parse_enabled or @scrape_status == :running}
                      title={
                        if not re_parse_enabled,
                          do: "No raw data — re-fetch required",
                          else: "Re-parse chapters from raw data"
                      }
                      class="text-sm px-3 py-1.5 rounded text-left disabled:opacity-50 disabled:cursor-not-allowed"
                      style="background-color: var(--reader-border); color: var(--reader-fg)"
                    >
                      ⟳ Re-parse from raw data
                    </button>

                    <%!-- New URL input --%>
                    <div class="flex gap-2">
                      <input
                        id={"new-url-#{s.slug}"}
                        type="url"
                        placeholder="https://…"
                        disabled={@scrape_status == :running}
                        class="flex-1 rounded px-2 py-1.5 text-sm border"
                        style="background-color: var(--reader-bg); color: var(--reader-fg); border-color: var(--reader-border)"
                      />
                      <button
                        phx-click="scrape_with_new_url"
                        phx-value-slug={s.slug}
                        disabled={@scrape_status == :running}
                        class="text-sm px-3 py-1.5 rounded disabled:opacity-50"
                        style="background-color: var(--reader-accent); color: #fff"
                        onclick={"this.setAttribute('phx-value-url', document.getElementById('new-url-#{s.slug}').value)"}
                      >
                        Scrape
                      </button>
                    </div>
                  </div>
                <% end %>
              </div>
            <% end %>
          </div>
        <% end %>
      </div>
    </div>
    """
  end

  # ── Private ───────────────────────────────────────────────────────────────

  @spec extract_slug(String.t()) :: String.t()
  defp extract_slug(url) do
    url
    |> URI.parse()
    |> Map.get(:path, "")
    |> String.split("/")
    |> Enum.reject(&(&1 == ""))
    |> List.last()
    |> String.trim()
  end

  @spec append_log(Phoenix.LiveView.Socket.t(), String.t()) :: Phoenix.LiveView.Socket.t()
  defp append_log(socket, line) do
    lines = Enum.take(socket.assigns.scrape_log ++ [line], -300)
    assign(socket, :scrape_log, lines)
  end

  @spec load_job_logs(integer()) :: [String.t()]
  defp load_job_logs(job_id) do
    sql = """
    WITH RECURSIVE all_jobs AS (
      SELECT $1::bigint AS job_id
      UNION ALL
      SELECT l.child_job_id
      FROM scrape_job_lineage l
      JOIN all_jobs a ON l.parent_job_id = a.job_id
    )
    SELECT message
    FROM scrape_job_logs
    WHERE oban_job_id IN (SELECT job_id FROM all_jobs)
    ORDER BY logged_at ASC
    """

    {:ok, %{rows: rows}} = Repo.query(sql, [job_id])
    Enum.map(rows, fn [message] -> message end)
  end

  # Returns true if the coordinator job or any of its descendants (at any depth)
  # are still in an active Oban state. Uses a recursive CTE to traverse the
  # full lineage tree, matching the same approach as `load_job_logs/1`.
  @spec pipeline_active?(integer()) :: boolean()
  defp pipeline_active?(coordinator_job_id) do
    sql = """
    WITH RECURSIVE all_jobs AS (
      SELECT $1::bigint AS job_id
      UNION ALL
      SELECT l.child_job_id
      FROM scrape_job_lineage l
      JOIN all_jobs a ON l.parent_job_id = a.job_id
    )
    SELECT EXISTS (
      SELECT 1
      FROM oban_jobs j
      WHERE j.id IN (SELECT job_id FROM all_jobs)
        AND j.state IN ('available', 'scheduled', 'executing', 'retryable')
    )
    """

    {:ok, %{rows: [[result]]}} = Repo.query(sql, [coordinator_job_id])
    result
  end

  # Returns the final state of a completed pipeline by inspecting descendant job states.
  # - :ok      — coordinator completed and all descendants in terminal non-discarded states
  # - :partial — coordinator completed but some descendants were discarded
  # - :error   — coordinator itself was discarded
  @spec pipeline_final_state(integer()) :: :ok | :partial | :error
  defp pipeline_final_state(coordinator_job_id) do
    coordinator_state =
      Repo.one(
        from(j in "oban_jobs",
          where: j.id == ^coordinator_job_id,
          select: j.state
        )
      )

    if coordinator_state == "discarded" do
      :error
    else
      sql = """
      WITH RECURSIVE all_jobs AS (
        SELECT $1::bigint AS job_id
        UNION ALL
        SELECT l.child_job_id
        FROM scrape_job_lineage l
        JOIN all_jobs a ON l.parent_job_id = a.job_id
      )
      SELECT EXISTS (
        SELECT 1
        FROM oban_jobs j
        WHERE j.id IN (SELECT job_id FROM all_jobs)
          AND j.state = 'discarded'
      )
      """

      {:ok, %{rows: [[any_discarded]]}} = Repo.query(sql, [coordinator_job_id])
      if any_discarded, do: :partial, else: :ok
    end
  end

  @spec find_missing_raw_chapters(integer()) ::
          {:nothing_missing} | {:no_chapter_list, pos_integer()} | {:ok, [map()]}
  defp find_missing_raw_chapters(series_id) do
    all_chapter_numbers =
      Repo.all(
        from(c in "chapters",
          where: c.series_id == ^series_id,
          select: c.global_number
        )
      )

    existing_raw_numbers =
      Repo.all(
        from(r in "scrape_raw_results",
          where:
            r.series_id == ^series_id and r.artifact_type == "chapter_content" and
              not is_nil(r.chapter_number),
          select: r.chapter_number
        )
      )

    missing_numbers = all_chapter_numbers -- existing_raw_numbers

    if missing_numbers == [] do
      {:nothing_missing}
    else
      case chapters_from_parsed_list(series_id, missing_numbers) do
        [] -> {:no_chapter_list, length(missing_numbers)}
        job_args -> {:ok, job_args}
      end
    end
  end

  @spec chapters_from_parsed_list(integer(), [integer()]) :: [map()]
  defp chapters_from_parsed_list(series_id, missing_numbers) do
    latest =
      Repo.one(
        from(p in ScrapeParsedResult,
          join: r in ScrapeRawResult,
          on: p.raw_result_id == r.id,
          where: r.series_id == ^series_id and r.artifact_type == "chapter_list",
          order_by: [desc: p.parsed_at],
          limit: 1,
          select: %{parsed_data: p.parsed_data, adapter_module: r.adapter_module}
        )
      )

    case latest do
      nil ->
        []

      %{parsed_data: parsed_data, adapter_module: adapter_module} ->
        (parsed_data["chapters"] || [])
        |> Enum.filter(fn c -> c["chapter_number"] in missing_numbers end)
        |> Enum.map(fn c ->
          %{
            "series_id" => series_id,
            "chapter_number" => c["chapter_number"],
            "chapter_url" => c["url"],
            "chapter_title" => c["title"],
            "adapter_module" => adapter_module
          }
        end)
    end
  end
end

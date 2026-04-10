defmodule RpdReaderWeb.ScrapperLive do
  @moduledoc """
  Dedicated page for managing series scraping.

  Displays all scraped series with their metadata (cover, title, synopsis,
  chapter count) and allows triggering a new scrape by submitting a series URL.

  The scrapper process runs via Port.open so output is streamed line-by-line
  back to the LiveView in real time. Each line is parsed as JSON (JSONL format):

  - `{"type":"log","message":"..."}` — progress message shown in the log
  - `{"type":"series","slug":"...","title":"...","synopsis":"..."}` — upsert series in DB
  - `{"type":"chapter","number":N,"title":"...","content":"...","word_count":N}` — write chapter to DB
  - `{"type":"done","total":N,"new":N,"skipped":N}` — completion summary
  - `{"type":"error","message":"..."}` — failure message

  Non-JSON lines are appended to the log as-is (safe fallback).

  Before opening the Port, ScrapperLive queries the highest chapter number
  already in the DB for the series slug and passes `--last N` to the scrapper,
  so only new chapters are downloaded.

  The command is auto-detected:
  - In production the `scrapper` wrapper is on PATH.
  - In dev the `uv run scrapper` invocation is used as a fallback.
  """

  use RpdReaderWeb, :live_view

  alias RpdReader.Catalog

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Scrapper")
     |> assign(:series, Catalog.list_series())
     |> assign(:form, to_form(%{"url" => ""}, as: :scrape))
     |> assign(:scrape_status, :idle)
     |> assign(:scrape_log, [])
     |> assign(:scrape_port, nil)
     |> assign(:scrape_url, nil)
     |> assign(:current_series, nil)
     |> assign(:expanded_series_slug, nil)}
  end

  @impl Phoenix.LiveView
  def handle_params(_params, _uri, socket) do
    {:noreply, socket}
  end

  @impl Phoenix.LiveView
  def handle_event("scrape", %{"scrape" => %{"url" => url}}, socket) do
    url = String.trim(url)

    if url == "" do
      {:noreply, put_flash(socket, :error, "Please enter a series URL")}
    else
      slug =
        url
        |> URI.parse()
        |> Map.get(:path, "")
        |> String.split("/")
        |> List.last()
        |> String.trim()

      last_n = Catalog.last_chapter_number(slug)

      {exec, base_args} = scrapper_executable()
      full_args = base_args ++ ["scrape", url, "--last", to_string(last_n)]

      port =
        Port.open(
          {:spawn_executable, exec},
          [:binary, :exit_status, {:line, 524_288}, :stderr_to_stdout, {:args, full_args}]
        )

      {:noreply,
       socket
       |> assign(:scrape_status, :running)
       |> assign(:scrape_log, [])
       |> assign(:scrape_port, port)
       |> assign(:scrape_url, url)
       |> assign(:current_series, nil)
       |> assign(:form, to_form(%{"url" => url}, as: :scrape))}
    end
  end

  @impl Phoenix.LiveView
  def handle_event("toggle_series", %{"slug" => slug}, socket) do
    expanded =
      if socket.assigns.expanded_series_slug == slug, do: nil, else: slug

    {:noreply, assign(socket, :expanded_series_slug, expanded)}
  end

  @impl Phoenix.LiveView
  def handle_event(
        "rescrape",
        %{"url" => url, "slug" => slug, "last" => last_str},
        socket
      ) do
    last_n = String.to_integer(last_str)
    {exec, base_args} = scrapper_executable()
    full_args = base_args ++ ["scrape", url, "--last", to_string(last_n), "--slug", slug]

    port =
      Port.open(
        {:spawn_executable, exec},
        [:binary, :exit_status, {:line, 524_288}, :stderr_to_stdout, {:args, full_args}]
      )

    {:noreply,
     socket
     |> assign(:scrape_status, :running)
     |> assign(:scrape_log, [])
     |> assign(:scrape_port, port)
     |> assign(:scrape_url, url)
     |> assign(:current_series, nil)}
  end

  @impl Phoenix.LiveView
  def handle_event("scrape_with_new_url", %{"url" => url, "slug" => slug}, socket) do
    url = String.trim(url)

    if url == "" do
      {:noreply, put_flash(socket, :error, "URL cannot be empty")}
    else
      last_n = Catalog.last_chapter_number(slug)
      {exec, base_args} = scrapper_executable()
      full_args = base_args ++ ["scrape", url, "--last", to_string(last_n), "--slug", slug]

      port =
        Port.open(
          {:spawn_executable, exec},
          [:binary, :exit_status, {:line, 524_288}, :stderr_to_stdout, {:args, full_args}]
        )

      {:noreply,
       socket
       |> assign(:scrape_status, :running)
       |> assign(:scrape_log, [])
       |> assign(:scrape_port, port)
       |> assign(:scrape_url, url)
       |> assign(:current_series, nil)}
    end
  end

  # Incoming line from the scrapper process — parse as JSONL and dispatch by type
  @impl Phoenix.LiveView
  def handle_info({port, {:data, {:eol, line}}}, %{assigns: %{scrape_port: port}} = socket) do
    socket = dispatch_line(line, socket)
    {:noreply, socket}
  end

  # Partial line (buffer overflow) — discard
  def handle_info({port, {:data, {:noeol, _}}}, %{assigns: %{scrape_port: port}} = socket) do
    {:noreply, socket}
  end

  # Process exited
  def handle_info({port, {:exit_status, code}}, %{assigns: %{scrape_port: port}} = socket) do
    status =
      if code == 0,
        do: {:done, :ok, "Scraping completed successfully."},
        else: {:done, :error, "Scraping failed (exit code #{code})."}

    {:noreply,
     socket
     |> assign(:scrape_status, status)
     |> assign(:scrape_port, nil)
     |> assign(:current_series, nil)
     |> assign(:series, Catalog.list_series())}
  end

  # Ignore unrelated messages
  def handle_info(_msg, socket), do: {:noreply, socket}

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div class="min-h-screen" style="background-color: var(--reader-bg)">
      <div class="max-w-3xl mx-auto px-4 py-12">
        <%!-- Flash errors --%>
        <%= if Phoenix.Flash.get(@flash, :error) do %>
          <div
            class="mb-4 rounded-lg px-4 py-3 text-sm"
            style="background-color: #fee2e2; color: #991b1b"
            role="alert"
          >
            {Phoenix.Flash.get(@flash, :error)}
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
          <.link
            href={~p"/users/log-out"}
            method="delete"
            class="text-sm hover:underline"
            style="color: var(--reader-fg-muted)"
          >
            Log out
          </.link>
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
                  </div>

                  <span class="text-xs" style="color: var(--reader-fg-muted)">
                    {if @expanded_series_slug == s.slug, do: "▲", else: "▼"}
                  </span>
                </button>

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
                        phx-value-last={to_string(s.last_chapter || 0)}
                        disabled={@scrape_status == :running}
                        class="text-sm px-3 py-1.5 rounded text-left disabled:opacity-50"
                        style="background-color: var(--reader-border); color: var(--reader-fg)"
                      >
                        ↺ {URI.parse(src.url).host}
                      </button>
                    <% end %>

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

  @spec dispatch_line(String.t(), Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  defp dispatch_line(line, socket) do
    case Jason.decode(line) do
      {:ok, %{"type" => "log", "message" => msg}} -> append_log(socket, msg)
      {:ok, %{"type" => "series"} = data} -> handle_series(data, socket)
      {:ok, %{"type" => "chapter"} = data} -> handle_chapter_line(data, socket)
      {:ok, %{"type" => "done"} = data} -> handle_done(data, socket)
      {:ok, %{"type" => "error", "message" => msg}} -> append_log(socket, "Error: #{msg}")
      {:error, _} -> handle_non_json(line, socket)
    end
  end

  @spec handle_series(map(), Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  defp handle_series(data, socket) do
    case Catalog.upsert_series(%{
           slug: data["slug"],
           title: data["title"],
           synopsis: data["synopsis"]
         }) do
      {:ok, series} ->
        if url = socket.assigns.scrape_url do
          Catalog.add_source_url(data["slug"], url)
        end

        assign(socket, :current_series, series)

      {:error, _} ->
        append_log(socket, "Warning: could not upsert series #{data["slug"]}")
    end
  end

  @spec handle_chapter_line(map(), Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  defp handle_chapter_line(data, socket) do
    socket = handle_chapter(socket, data)

    append_log(
      socket,
      "Chapter #{data["number"]} — #{data["title"]} (#{data["word_count"]} words)"
    )
  end

  @spec handle_done(map(), Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  defp handle_done(data, socket) do
    msg =
      "Done. #{data["new"]} new chapter(s), #{data["skipped"]} skipped (#{data["total"]} total free)."

    append_log(socket, msg)
  end

  @spec handle_non_json(String.t(), Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  defp handle_non_json(line, socket) do
    clean =
      line
      |> String.replace(~r/\e\[[0-9;]*[a-zA-Z]/, "")
      |> String.replace("\r", "")
      |> String.trim()

    if clean != "", do: append_log(socket, clean), else: socket
  end

  @spec handle_chapter(Phoenix.LiveView.Socket.t(), map()) :: Phoenix.LiveView.Socket.t()
  defp handle_chapter(%{assigns: %{current_series: nil}} = socket, data) do
    append_log(
      socket,
      "Warning: chapter #{data["number"]} received before series metadata, skipping."
    )
  end

  defp handle_chapter(%{assigns: %{current_series: series}} = socket, data) do
    attrs = %{
      number: data["number"],
      title: data["title"],
      content: data["content"],
      word_count: data["word_count"] || 0
    }

    case Catalog.upsert_scraped_chapter(series, attrs) do
      {:ok, _} -> socket
      {:error, _} -> append_log(socket, "Warning: could not write chapter #{data["number"]}")
    end
  end

  @spec append_log(Phoenix.LiveView.Socket.t(), String.t()) :: Phoenix.LiveView.Socket.t()
  defp append_log(socket, line) do
    lines = Enum.take(socket.assigns.scrape_log ++ [line], -300)
    assign(socket, :scrape_log, lines)
  end

  @spec scrapper_executable() :: {String.t(), [String.t()]}
  defp scrapper_executable do
    case System.find_executable("scrapper") do
      nil ->
        uv = System.find_executable("uv") || raise "Neither 'scrapper' nor 'uv' found in PATH"
        {uv, ["run", "scrapper"]}

      path ->
        {path, []}
    end
  end
end

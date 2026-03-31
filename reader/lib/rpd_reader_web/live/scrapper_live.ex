defmodule RpdReaderWeb.ScrapperLive do
  @moduledoc """
  Dedicated page for managing series scraping.

  Displays all scraped series with their metadata (cover, title, synopsis,
  chapter count, last scraped date) and allows triggering a new scrape by
  submitting a series URL.

  The scrapper process runs via Port.open so output is streamed line-by-line
  back to the LiveView in real time. The command is auto-detected:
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
     |> assign(:scrape_port, nil)}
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
      {exec, base_args} = scrapper_executable()
      full_args = base_args ++ ["scrape", url]

      port =
        Port.open(
          {:spawn_executable, exec},
          [:binary, :exit_status, {:line, 4096}, :stderr_to_stdout, {:args, full_args}]
        )

      {:noreply,
       socket
       |> assign(:scrape_status, :running)
       |> assign(:scrape_log, [])
       |> assign(:scrape_port, port)
       |> assign(:form, to_form(%{"url" => url}, as: :scrape))}
    end
  end

  # Incoming line from the scrapper process
  @impl Phoenix.LiveView
  def handle_info({port, {:data, {:eol, line}}}, %{assigns: %{scrape_port: port}} = socket) do
    clean = strip_ansi(line)

    socket =
      if clean != "" do
        # Keep last 300 lines to avoid unbounded memory growth
        lines = Enum.take(socket.assigns.scrape_log ++ [clean], -300)
        assign(socket, :scrape_log, lines)
      else
        socket
      end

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
     |> assign(:series, Catalog.list_series())}
  end

  # Ignore unrelated messages
  def handle_info(_msg, socket), do: {:noreply, socket}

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
                  <.link
                    navigate={~p"/serie/#{s.slug}"}
                    class="font-semibold hover:underline"
                    style="color: var(--reader-fg)"
                  >
                    {s.title}
                  </.link>
                  <p class="text-sm mt-0.5" style="color: var(--reader-fg-muted)">
                    {s.chapter_count} chapter{if s.chapter_count != 1, do: "s", else: ""}
                    <%= if s.last_chapter do %>
                      · last ch. {s.last_chapter}
                    <% end %>
                  </p>
                  <%= if s.last_scraped_at do %>
                    <p class="text-xs mt-0.5" style="color: var(--reader-fg-muted)">
                      Scraped {format_date(s.last_scraped_at)}
                    </p>
                  <% end %>
                </div>
              </div>
            <% end %>
          </div>
        <% end %>
      </div>
    </div>
    """
  end

  # ── Private ───────────────────────────────────────────────────────────────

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

  @spec strip_ansi(String.t()) :: String.t()
  defp strip_ansi(str) do
    str
    |> String.replace(~r/\e\[[0-9;]*[a-zA-Z]/, "")
    |> String.replace("\r", "")
    |> String.trim()
  end

  defp format_date(iso_string) do
    case DateTime.from_iso8601(iso_string) do
      {:ok, dt, _} -> Calendar.strftime(dt, "%Y-%m-%d")
      _ -> iso_string
    end
  end
end

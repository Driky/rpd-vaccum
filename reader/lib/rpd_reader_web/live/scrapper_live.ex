defmodule RpdReaderWeb.ScrapperLive do
  @moduledoc """
  Dedicated page for managing series scraping.

  Displays all scraped series with their metadata (cover, title, synopsis,
  chapter count, last scraped date) and allows triggering a new scrape by
  submitting a series URL.

  The scrapper process (`uv run scrapper scrape <url>`) runs in a background
  Task and the LiveView refreshes the series list when it completes.
  """

  use RpdReaderWeb, :live_view

  alias RpdReader.Catalog

  @scrapper_dir Application.compile_env(:rpd_reader, :scrapper_dir)

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Scrapper")
     |> assign(:series, Catalog.list_series())
     |> assign(:form, to_form(%{"url" => ""}, as: :scrape))
     |> assign(:scrape_status, :idle)
     |> assign(:scrape_log, nil)}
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
      pid = self()
      scrapper_dir = @scrapper_dir

      Task.start(fn ->
        result =
          System.cmd("uv", ["run", "scrapper", "scrape", url],
            cd: scrapper_dir,
            stderr_to_stdout: true
          )

        send(pid, {:scrape_done, result})
      end)

      {:noreply,
       socket
       |> assign(:scrape_status, :running)
       |> assign(:scrape_log, nil)
       |> assign(:form, to_form(%{"url" => url}, as: :scrape))}
    end
  end

  @impl Phoenix.LiveView
  def handle_info({:scrape_done, {output, 0}}, socket) do
    {:noreply,
     socket
     |> assign(:scrape_status, {:done, :ok, "Scraping completed successfully."})
     |> assign(:scrape_log, output)
     |> assign(:series, Catalog.list_series())}
  end

  def handle_info({:scrape_done, {output, exit_code}}, socket) do
    {:noreply,
     socket
     |> assign(:scrape_status, {:done, :error, "Scraping failed (exit #{exit_code})."})
     |> assign(:scrape_log, output)}
  end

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

          <%!-- Status banner --%>
          <%= case @scrape_status do %>
            <% :idle -> %>
            <% :running -> %>
              <div class="mt-4 flex items-center gap-2 text-sm" style="color: var(--reader-fg-muted)">
                <span
                  class="animate-spin inline-block w-4 h-4 border-2 rounded-full border-t-transparent"
                  style="border-color: var(--reader-accent); border-top-color: transparent"
                >
                </span>
                Scraping in progress… this may take a few minutes.
              </div>
            <% {:done, :ok, msg} -> %>
              <div
                class="mt-4 rounded-lg px-4 py-3 text-sm"
                style="background-color: #dcfce7; color: #166534"
              >
                {msg}
              </div>
            <% {:done, :error, msg} -> %>
              <div
                class="mt-4 rounded-lg px-4 py-3 text-sm"
                style="background-color: #fee2e2; color: #991b1b"
              >
                {msg}
              </div>
          <% end %>

          <%!-- Log output --%>
          <%= if @scrape_log do %>
            <details class="mt-4">
              <summary
                class="cursor-pointer text-sm"
                style="color: var(--reader-fg-muted)"
              >
                Scrapper output
              </summary>
              <pre
                class="mt-2 text-xs rounded-lg p-3 overflow-x-auto"
                style="background-color: var(--reader-bg); color: var(--reader-fg-muted)"
              >{@scrape_log}</pre>
            </details>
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

  # ── Helpers ───────────────────────────────────────────────────────────────

  defp format_date(iso_string) do
    case DateTime.from_iso8601(iso_string) do
      {:ok, dt, _} -> Calendar.strftime(dt, "%Y-%m-%d")
      _ -> iso_string
    end
  end
end

defmodule RpdReaderWeb.SeriesLive do
  @moduledoc """
  Lists all available series (:index) or the chapter list for a single series (:show).
  """

  use RpdReaderWeb, :live_view

  alias RpdReader.Catalog

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, socket}
  end

  @impl Phoenix.LiveView
  def handle_params(params, _uri, socket) do
    socket =
      case socket.assigns.live_action do
        :index -> assign_series_list(socket)
        :show -> assign_chapter_list(socket, params["series"])
      end

    {:noreply, socket}
  end

  defp assign_series_list(socket) do
    series = Catalog.list_series()
    socket |> assign(:page_title, "RPD Reader") |> assign(:series, series)
  end

  defp assign_chapter_list(socket, series_slug) do
    chapters = Catalog.list_chapters(series_slug)

    series_title =
      series_slug |> String.split("-") |> Enum.map_join(" ", &String.capitalize/1)

    socket
    |> assign(:page_title, series_title)
    |> assign(:series_slug, series_slug)
    |> assign(:series_title, series_title)
    |> assign(:chapters, chapters)
  end

  @impl Phoenix.LiveView
  def render(%{live_action: :index} = assigns) do
    ~H"""
    <div class="min-h-screen" style="background-color: var(--reader-bg)">
      <div class="max-w-3xl mx-auto px-4 py-12">
        <h1 class="text-3xl font-bold mb-2" style="color: var(--reader-fg)">RPD Reader</h1>
        <p class="mb-8" style="color: var(--reader-fg-muted)">Your personal webnovel library</p>

        <%= if @series == [] do %>
          <div
            class="rounded-lg p-8 text-center"
            style="background-color: var(--reader-surface); color: var(--reader-fg-muted)"
          >
            <p class="text-lg">No series found.</p>
            <p class="text-sm mt-2">Run the scrapper to download chapters first.</p>
          </div>
        <% else %>
          <div class="grid gap-4">
            <%= for s <- @series do %>
              <.link
                navigate={~p"/#{s.slug}"}
                class="block rounded-lg p-5 border transition-opacity hover:opacity-80"
                style="background-color: var(--reader-surface); border-color: var(--reader-border)"
              >
                <h2 class="text-lg font-semibold mb-1" style="color: var(--reader-fg)">
                  {s.title}
                </h2>
                <p class="text-sm" style="color: var(--reader-fg-muted)">
                  {s.chapter_count} chapter{if s.chapter_count != 1, do: "s", else: ""}
                </p>
              </.link>
            <% end %>
          </div>
        <% end %>
      </div>
    </div>
    """
  end

  def render(%{live_action: :show} = assigns) do
    ~H"""
    <div class="min-h-screen" style="background-color: var(--reader-bg)">
      <div class="max-w-3xl mx-auto px-4 py-12">
        <div class="mb-6">
          <.link navigate={~p"/"} class="text-sm hover:underline" style="color: var(--reader-accent)">
            ← All series
          </.link>
        </div>

        <h1 class="text-3xl font-bold mb-8" style="color: var(--reader-fg)">{@series_title}</h1>

        <%= if @chapters == [] do %>
          <p style="color: var(--reader-fg-muted)">No chapters found for this series.</p>
        <% else %>
          <div class="divide-y" style="border-color: var(--reader-border)">
            <%= for chapter <- @chapters do %>
              <.link
                navigate={~p"/#{@series_slug}/#{chapter.number}"}
                class="flex items-center py-3 px-2 hover:opacity-80 transition-opacity"
              >
                <span class="w-12 text-sm shrink-0" style="color: var(--reader-fg-muted)">
                  {chapter.number}
                </span>
                <span style="color: var(--reader-fg)">{chapter.title}</span>
              </.link>
            <% end %>
          </div>
        <% end %>
      </div>
    </div>
    """
  end
end

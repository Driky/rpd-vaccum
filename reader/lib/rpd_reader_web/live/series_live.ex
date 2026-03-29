defmodule RpdReaderWeb.SeriesLive do
  @moduledoc """
  Lists all available series (:index) or the chapter list for a single series (:show).

  For the `:show` action, reading progress is loaded from the database and displayed
  next to each chapter. Users can toggle individual chapters as read/unread and use
  the "Continue reading" button to jump to the next unread chapter.
  """

  use RpdReaderWeb, :live_view

  alias RpdReader.Catalog
  alias RpdReader.Reading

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
    user = socket.assigns.current_scope.user

    series_title =
      series_slug |> String.split("-") |> Enum.map_join(" ", &String.capitalize/1)

    read_numbers = Reading.list_read_numbers(user.id, series_slug)
    next_chapter = Reading.next_to_read(user.id, series_slug)

    socket
    |> assign(:page_title, series_title)
    |> assign(:series_slug, series_slug)
    |> assign(:series_title, series_title)
    |> assign(:chapters, chapters)
    |> assign(:read_numbers, read_numbers)
    |> assign(:next_chapter, next_chapter)
  end

  @impl Phoenix.LiveView
  def handle_event("toggle_read", %{"number" => n}, socket) do
    number = String.to_integer(n)
    user = socket.assigns.current_scope.user
    series = socket.assigns.series_slug

    read_numbers =
      if MapSet.member?(socket.assigns.read_numbers, number) do
        Reading.mark_unread(user.id, series, number)
        MapSet.delete(socket.assigns.read_numbers, number)
      else
        Reading.mark_read(user.id, series, number)
        MapSet.put(socket.assigns.read_numbers, number)
      end

    next_chapter = Reading.next_to_read(user.id, series)

    {:noreply, assign(socket, read_numbers: read_numbers, next_chapter: next_chapter)}
  end

  @impl Phoenix.LiveView
  def render(%{live_action: :index} = assigns) do
    ~H"""
    <div class="min-h-screen" style="background-color: var(--reader-bg)">
      <div class="max-w-3xl mx-auto px-4 py-12">
        <div class="flex items-center justify-between mb-8">
          <div>
            <h1 class="text-3xl font-bold mb-2" style="color: var(--reader-fg)">RPD Reader</h1>
            <p style="color: var(--reader-fg-muted)">Your personal webnovel library</p>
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
        <div class="flex items-center justify-between mb-6">
          <.link navigate={~p"/"} class="text-sm hover:underline" style="color: var(--reader-accent)">
            ← All series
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

        <h1 class="text-3xl font-bold mb-4" style="color: var(--reader-fg)">{@series_title}</h1>

        <%= if @chapters != [] do %>
          <div class="mb-6">
            <.link
              navigate={~p"/#{@series_slug}/#{@next_chapter}"}
              class="inline-flex items-center gap-2 px-4 py-2 rounded-lg text-sm font-medium transition-opacity hover:opacity-80"
              style="background-color: var(--reader-accent); color: #fff"
            >
              Continue reading → Chapter {@next_chapter}
            </.link>
          </div>
        <% end %>

        <%= if @chapters == [] do %>
          <p style="color: var(--reader-fg-muted)">No chapters found for this series.</p>
        <% else %>
          <div class="divide-y" style="border-color: var(--reader-border)">
            <%= for chapter <- @chapters do %>
              <div class="flex items-center py-3 px-2 gap-3">
                <button
                  phx-click="toggle_read"
                  phx-value-number={chapter.number}
                  class="shrink-0 w-6 h-6 rounded-full border flex items-center justify-center transition-colors hover:opacity-80"
                  style={[
                    "border-color: var(--reader-border)",
                    if(MapSet.member?(@read_numbers, chapter.number),
                      do: "background-color: var(--reader-accent); color: #fff",
                      else: "background-color: transparent; color: transparent"
                    )
                  ]}
                  title={
                    if MapSet.member?(@read_numbers, chapter.number),
                      do: "Mark unread",
                      else: "Mark read"
                  }
                >
                  ✓
                </button>
                <.link
                  navigate={~p"/#{@series_slug}/#{chapter.number}"}
                  class="flex items-center flex-1 min-w-0 hover:opacity-80 transition-opacity"
                >
                  <span class="w-12 text-sm shrink-0" style="color: var(--reader-fg-muted)">
                    {chapter.number}
                  </span>
                  <span style={[
                    "color: var(--reader-fg)",
                    MapSet.member?(@read_numbers, chapter.number) && "opacity: 0.5"
                  ]}>
                    {chapter.title}
                  </span>
                </.link>
              </div>
            <% end %>
          </div>
        <% end %>
      </div>
    </div>
    """
  end
end

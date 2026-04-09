defmodule RpdReaderWeb.ChapterLive do
  @moduledoc """
  Renders a single chapter with reader personalization and chapter preloading.

  ## Navigation
  Uses `push_patch/2` so the LiveView process is NOT remounted when navigating
  between chapters. `handle_params/3` loads the new chapter while preserving
  UI state (e.g. whether the settings panel is open).

  Two URL patterns are supported:
  - Flat series: `/serie/:series/:chapter` — chapter identified by global_number
  - Volumed series: `/serie/:series/volume/:vol/chapter/:ch` — identified by
    (volume_number, chapter_within_volume)

  ## Preloading
  After each chapter load, the prev and next chapters are fetched synchronously
  using `Catalog.get_prev_chapter/2` and `get_next_chapter/2`, which work
  correctly across volume boundaries.

  ## Personalization
  Theme, font, font-size and line-height are stored in localStorage and applied
  by the ReaderPrefs JS hook (defined in assets/js/app.js). Setting changes are
  dispatched as "reader:update-pref" CustomEvents — no server round-trip needed.

  ## Reading progress
  The `ChapterProgress` JS hook tracks scroll depth. When 75% of the chapter
  content is scrolled past, it pushes the `"chapter_read"` event to the server
  which marks the chapter as read using the chapter's database ID.
  """

  use RpdReaderWeb, :live_view

  alias RpdReader.Catalog
  alias RpdReader.Reading

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, socket}
  end

  # ── handle_params: flat series (/serie/:series/:chapter) ──────────────────

  @impl Phoenix.LiveView
  def handle_params(%{"series" => series_slug, "chapter" => chapter_str}, _uri, socket) do
    number = parse_number(chapter_str)
    user = socket.assigns.current_scope.user

    series_meta = Catalog.get_series_meta(series_slug)
    series_id = if series_meta, do: series_meta.id, else: nil

    chapter = Catalog.get_chapter(series_slug, number)

    is_read =
      if chapter && series_id do
        MapSet.member?(Reading.list_read_chapter_ids(user.id, series_id), chapter.id)
      else
        false
      end

    socket =
      socket
      |> assign(:series, series_slug)
      |> assign(:series_id, series_id)
      |> assign(:series_title, (series_meta && series_meta.title) || humanize(series_slug))
      |> assign(:chapter, chapter)
      |> assign(:is_read, is_read)
      |> assign(:page_title, chapter_title(chapter, number))
      |> preload_adjacent(series_slug, chapter && chapter.id)

    {:noreply, socket}
  end

  # ── handle_params: volumed series (/serie/:series/volume/:vol/chapter/:ch) ─

  def handle_params(
        %{"series" => series_slug, "vol" => vol_str, "ch" => ch_str},
        _uri,
        socket
      ) do
    vol = parse_number(vol_str)
    ch = parse_number(ch_str)
    user = socket.assigns.current_scope.user

    series_meta = Catalog.get_series_meta(series_slug)
    series_id = if series_meta, do: series_meta.id, else: nil

    chapter = Catalog.get_chapter(series_slug, vol, ch)

    is_read =
      if chapter && series_id do
        MapSet.member?(Reading.list_read_chapter_ids(user.id, series_id), chapter.id)
      else
        false
      end

    socket =
      socket
      |> assign(:series, series_slug)
      |> assign(:series_id, series_id)
      |> assign(:series_title, (series_meta && series_meta.title) || humanize(series_slug))
      |> assign(:chapter, chapter)
      |> assign(:is_read, is_read)
      |> assign(:page_title, chapter_title(chapter, ch))
      |> preload_adjacent(series_slug, chapter && chapter.id)

    {:noreply, socket}
  end

  # ── Events ────────────────────────────────────────────────────────────────

  @impl Phoenix.LiveView
  def handle_event("navigate_prev", _, socket) do
    prev = socket_chapter(socket.assigns[:prev_chapter])

    if prev do
      {:noreply, push_patch(socket, to: chapter_path(socket.assigns.series, prev))}
    else
      {:noreply, socket}
    end
  end

  def handle_event("navigate_next", _, socket) do
    next = socket_chapter(socket.assigns[:next_chapter])

    if next do
      {:noreply, push_patch(socket, to: chapter_path(socket.assigns.series, next))}
    else
      {:noreply, socket}
    end
  end

  def handle_event("chapter_read", _params, socket) do
    user = socket.assigns.current_scope.user
    chapter = socket.assigns.chapter

    if chapter do
      Reading.mark_read(user.id, chapter.id)
    end

    {:noreply, assign(socket, :is_read, true)}
  end

  # ── Render ────────────────────────────────────────────────────────────────

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div class="min-h-screen flex flex-col" style="background-color: var(--reader-bg)">
      <%!-- Top navigation bar --%>
      <header
        class="sticky top-0 z-10 flex items-center justify-between px-4 py-3 border-b"
        style="background-color: var(--reader-nav-bg); border-color: var(--reader-border)"
      >
        <div class="flex items-center gap-3 min-w-0">
          <.link
            navigate={~p"/serie/#{@series}"}
            class="shrink-0 hover:opacity-70 transition-opacity"
            style="color: var(--reader-accent)"
          >
            ←
          </.link>
          <span class="text-sm font-medium truncate" style="color: var(--reader-fg-muted)">
            {@series_title}
          </span>
          <%= if @is_read do %>
            <span class="text-xs shrink-0" style="color: var(--reader-accent)" title="Read">✓</span>
          <% end %>
        </div>
      </header>

      <%!-- Chapter content --%>
      <main class="flex-1 max-w-2xl w-full mx-auto px-4 py-10">
        <%= if @chapter do %>
          <h1
            class="font-bold mb-8"
            style="color: var(--reader-fg); font-size: calc(var(--reader-font-size) * 1.4); font-family: var(--reader-font)"
          >
            {@chapter.title}
          </h1>

          <div
            id="chapter-content"
            class="reader-content"
            phx-hook="ChapterProgress"
            data-chapter={@chapter.id}
          >
            {raw(@chapter.html)}
          </div>
        <% else %>
          <div class="text-center py-20" style="color: var(--reader-fg-muted)">
            <p class="text-lg">Chapter not available</p>
            <p class="text-sm mt-2">This chapter may be behind a paywall.</p>
          </div>
        <% end %>
      </main>

      <%!-- Bottom navigation --%>
      <footer
        class="flex items-center justify-between px-4 py-4 border-t"
        style="background-color: var(--reader-nav-bg); border-color: var(--reader-border)"
      >
        <button
          phx-click="navigate_prev"
          disabled={is_nil(socket_chapter(assigns[:prev_chapter]))}
          class="flex items-center gap-2 px-4 py-2 rounded-lg border text-sm font-medium transition-opacity hover:opacity-70 disabled:opacity-30"
          style="border-color: var(--reader-border); color: var(--reader-fg)"
        >
          ← Previous
        </button>

        <span class="text-sm" style="color: var(--reader-fg-muted)">
          {chapter_display(@chapter)}
        </span>

        <button
          phx-click="navigate_next"
          disabled={is_nil(socket_chapter(assigns[:next_chapter]))}
          class="flex items-center gap-2 px-4 py-2 rounded-lg border text-sm font-medium transition-opacity hover:opacity-70 disabled:opacity-30"
          style="border-color: var(--reader-border); color: var(--reader-fg)"
        >
          Next →
        </button>
      </footer>
    </div>
    """
  end

  # ── Helpers ───────────────────────────────────────────────────────────────

  @spec preload_adjacent(Phoenix.LiveView.Socket.t(), String.t(), pos_integer() | nil) ::
          Phoenix.LiveView.Socket.t()
  defp preload_adjacent(socket, _series, nil) do
    socket
    |> assign(:prev_chapter, nil)
    |> assign(:next_chapter, nil)
  end

  defp preload_adjacent(socket, series, chapter_id) do
    socket
    |> assign(:prev_chapter, Catalog.get_prev_chapter(series, chapter_id))
    |> assign(:next_chapter, Catalog.get_next_chapter(series, chapter_id))
  end

  # Returns the chapter map, or nil if none.
  @spec socket_chapter(term()) :: map() | nil
  defp socket_chapter(chapter) when is_map(chapter), do: chapter
  defp socket_chapter(_), do: nil

  @spec chapter_path(String.t(), map()) :: String.t()
  defp chapter_path(series_slug, %{volume_number: nil, number: number}) do
    ~p"/serie/#{series_slug}/#{number}"
  end

  defp chapter_path(series_slug, %{volume_number: vol, number: ch}) when not is_nil(vol) do
    ~p"/serie/#{series_slug}/volume/#{vol}/chapter/#{ch}"
  end

  @spec chapter_display(map() | nil) :: String.t()
  defp chapter_display(%{volume_number: nil, number: n}), do: "Chapter #{n}"
  defp chapter_display(%{volume_number: v, number: n}) when not is_nil(v), do: "Vol #{v} Ch #{n}"
  defp chapter_display(_), do: ""

  @spec parse_number(String.t()) :: pos_integer()
  defp parse_number(str) do
    case Integer.parse(str) do
      {n, _} when n > 0 -> n
      _ -> 1
    end
  end

  @spec humanize(String.t()) :: String.t()
  defp humanize(slug) do
    slug |> String.split("-") |> Enum.map_join(" ", &String.capitalize/1)
  end

  @spec chapter_title(map() | nil, pos_integer()) :: String.t()
  defp chapter_title(nil, number), do: "Chapter #{number}"
  defp chapter_title(%{title: title}, _number), do: title
end

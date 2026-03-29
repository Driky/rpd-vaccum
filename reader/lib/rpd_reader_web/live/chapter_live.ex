defmodule RpdReaderWeb.ChapterLive do
  @moduledoc """
  Renders a single chapter with reader personalization and chapter preloading.

  ## Navigation
  Uses `push_patch/2` so the LiveView process is NOT remounted when navigating
  between chapters. `handle_params/3` loads the new chapter while preserving
  UI state (e.g. whether the settings panel is open).

  ## Preloading
  After each chapter load, `assign_async/3` fetches the prev and next chapters
  in background tasks. When the user navigates, the content is already in assigns.

  ## Personalization
  Theme, font, font-size and line-height are stored in localStorage and applied
  by the ReaderPrefs JS hook (defined in assets/js/app.js). Setting changes are
  dispatched as "reader:update-pref" CustomEvents — no server round-trip needed.

  ## Reading progress
  The `ChapterProgress` JS hook tracks scroll depth. When 75% of the chapter
  content is scrolled past, it pushes the `"chapter_read"` event to the server
  which marks the chapter as read for the current user.
  """

  use RpdReaderWeb, :live_view

  alias RpdReader.Catalog
  alias RpdReader.Reading

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, assign(socket, :show_settings, false)}
  end

  @impl Phoenix.LiveView
  def handle_params(%{"series" => series, "chapter" => chapter_str}, _uri, socket) do
    number = parse_number(chapter_str)
    user = socket.assigns.current_scope.user

    chapter = Catalog.get_chapter(series, number)
    is_read = MapSet.member?(Reading.list_read_numbers(user.id, series), number)

    socket =
      socket
      |> assign(:series, series)
      |> assign(:series_title, humanize(series))
      |> assign(:number, number)
      |> assign(:chapter, chapter)
      |> assign(:is_read, is_read)
      |> assign(:page_title, chapter_title(chapter, number))
      # Reset settings panel on navigation
      |> assign(:show_settings, false)
      |> preload_adjacent(series, number)

    {:noreply, socket}
  end

  @impl Phoenix.LiveView
  def handle_async(:prev_chapter, {:ok, %{prev_chapter: prev}}, socket) do
    {:noreply, assign(socket, :prev_chapter, prev)}
  end

  def handle_async(:next_chapter, {:ok, %{next_chapter: next}}, socket) do
    {:noreply, assign(socket, :next_chapter, next)}
  end

  def handle_async(_name, {:exit, _reason}, socket) do
    {:noreply, socket}
  end

  # ── Events ────────────────────────────────────────────────────────────────

  @impl Phoenix.LiveView
  def handle_event("toggle_settings", _, socket) do
    {:noreply, assign(socket, :show_settings, !socket.assigns.show_settings)}
  end

  def handle_event("navigate_prev", _, socket) do
    n = socket.assigns.number - 1

    if n >= 1 do
      {:noreply, push_patch(socket, to: ~p"/serie/#{socket.assigns.series}/#{n}")}
    else
      {:noreply, socket}
    end
  end

  def handle_event("navigate_next", _, socket) do
    n = socket.assigns.number + 1
    next = socket.assigns[:next_chapter]

    if next != nil do
      {:noreply, push_patch(socket, to: ~p"/serie/#{socket.assigns.series}/#{n}")}
    else
      {:noreply, socket}
    end
  end

  def handle_event("chapter_read", _params, socket) do
    user = socket.assigns.current_scope.user
    Reading.mark_read(user.id, socket.assigns.series, socket.assigns.number)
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

        <div class="flex items-center gap-3">
          <.link
            href={~p"/users/log-out"}
            method="delete"
            class="text-sm hover:underline shrink-0"
            style="color: var(--reader-fg-muted)"
          >
            Log out
          </.link>
          <button
            phx-click="toggle_settings"
            class="shrink-0 px-3 py-1 rounded-md text-sm font-medium border transition-opacity hover:opacity-70"
            style="border-color: var(--reader-border); color: var(--reader-fg); background-color: var(--reader-surface)"
            aria-label="Reading settings"
          >
            Aa
          </button>
        </div>
      </header>

      <%!-- Settings panel (slide-in overlay) --%>
      <%= if @show_settings do %>
        <%!-- Backdrop: sits behind the panel, closes on click --%>
        <div class="fixed inset-0 z-20" phx-click="toggle_settings"></div>
        <%!-- Panel: sits in front of backdrop, clicks don't reach backdrop --%>
        <div
          class="fixed right-0 top-0 z-30 w-80 h-full overflow-y-auto p-6 shadow-xl"
          style="background-color: var(--reader-surface); border-left: 1px solid var(--reader-border)"
        >
          <h2 class="text-lg font-semibold mb-5" style="color: var(--reader-fg)">
            Reading Settings
          </h2>

          <%!-- Theme selection --%>
          <.settings_section label="Theme">
            <div class="grid grid-cols-5 gap-2">
              <%= for {name, label, bg, fg} <- themes() do %>
                <button
                  phx-click={JS.dispatch("reader:update-pref", detail: %{key: "theme", value: name})}
                  class="flex flex-col items-center gap-1 p-2 rounded-lg border-2 transition-all hover:opacity-80"
                  style={"background-color: #{bg}; border-color: #{fg}20"}
                  title={label}
                >
                  <span class="text-xs font-medium" style={"color: #{fg}"}>{label}</span>
                </button>
              <% end %>
            </div>
          </.settings_section>

          <%!-- Font selection --%>
          <.settings_section label="Font">
            <div class="flex flex-col gap-1">
              <%= for {key, label, style} <- fonts() do %>
                <button
                  phx-click={JS.dispatch("reader:update-pref", detail: %{key: "font", value: key})}
                  class="text-left px-3 py-2 rounded-md border transition-opacity hover:opacity-70"
                  style={"#{style}; background-color: var(--reader-bg); border-color: var(--reader-border); color: var(--reader-fg)"}
                >
                  {label}
                </button>
              <% end %>
            </div>
          </.settings_section>

          <%!-- Font size --%>
          <.settings_section label="Font Size">
            <div class="flex items-center gap-3">
              <button
                phx-click={
                  JS.dispatch("reader:update-pref", detail: %{key: "fontSize", value: "dec"})
                }
                class="px-3 py-2 rounded border text-base font-bold leading-none hover:opacity-70"
                style="border-color: var(--reader-border); color: var(--reader-fg)"
              >
                −
              </button>
              <span
                id="reader-font-size-display"
                class="text-sm font-medium w-14 text-center"
                style="color: var(--reader-fg)"
              >
                18px
              </span>
              <button
                phx-click={
                  JS.dispatch("reader:update-pref", detail: %{key: "fontSize", value: "inc"})
                }
                class="px-3 py-2 rounded border text-base font-bold leading-none hover:opacity-70"
                style="border-color: var(--reader-border); color: var(--reader-fg)"
              >
                +
              </button>
            </div>
          </.settings_section>

          <%!-- Line height --%>
          <.settings_section label="Line Spacing">
            <div class="flex gap-2">
              <%= for {value, label} <- [{"1.5", "Tight"}, {"1.8", "Normal"}, {"2.2", "Loose"}] do %>
                <button
                  phx-click={
                    JS.dispatch("reader:update-pref", detail: %{key: "lineHeight", value: value})
                  }
                  class="flex-1 px-3 py-2 rounded border text-sm hover:opacity-70"
                  style="border-color: var(--reader-border); color: var(--reader-fg); background-color: var(--reader-bg)"
                >
                  {label}
                </button>
              <% end %>
            </div>
          </.settings_section>
        </div>
      <% end %>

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
            data-chapter={@number}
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
          disabled={@number <= 1}
          class="flex items-center gap-2 px-4 py-2 rounded-lg border text-sm font-medium transition-opacity hover:opacity-70 disabled:opacity-30"
          style="border-color: var(--reader-border); color: var(--reader-fg)"
        >
          ← Previous
        </button>

        <span class="text-sm" style="color: var(--reader-fg-muted)">
          Chapter {@number}
        </span>

        <button
          phx-click="navigate_next"
          disabled={is_nil(socket_next_chapter(assigns))}
          class="flex items-center gap-2 px-4 py-2 rounded-lg border text-sm font-medium transition-opacity hover:opacity-70 disabled:opacity-30"
          style="border-color: var(--reader-border); color: var(--reader-fg)"
        >
          Next →
        </button>
      </footer>
    </div>
    """
  end

  # ── Components ────────────────────────────────────────────────────────────

  attr :label, :string, required: true
  slot :inner_block, required: true

  defp settings_section(assigns) do
    ~H"""
    <div class="mb-6">
      <p
        class="text-xs font-semibold uppercase tracking-wider mb-2"
        style="color: var(--reader-fg-muted)"
      >
        {@label}
      </p>
      {render_slot(@inner_block)}
    </div>
    """
  end

  # ── Helpers ───────────────────────────────────────────────────────────────

  @spec themes() :: [{String.t(), String.t(), String.t(), String.t()}]
  defp themes do
    [
      {"light", "Light", "#ffffff", "#1a1a1a"},
      {"dark", "Dark", "#121212", "#e8e8e8"},
      {"sepia", "Sepia", "#f5e6c8", "#3d2b1f"},
      {"forest", "Forest", "#1a2418", "#c8d8c0"},
      {"ocean", "Ocean", "#0d1b2a", "#c8dff0"}
    ]
  end

  @spec fonts() :: [{String.t(), String.t(), String.t()}]
  defp fonts do
    [
      {"literata", "Literata", "font-family: 'Literata', Georgia, serif"},
      {"merriweather", "Merriweather", "font-family: 'Merriweather', Georgia, serif"},
      {"inter", "Inter", "font-family: 'Inter', system-ui, sans-serif"},
      {"open-sans", "Open Sans", "font-family: 'Open Sans', system-ui, sans-serif"},
      {"jetbrains", "JetBrains Mono", "font-family: 'JetBrains Mono', monospace"}
    ]
  end

  @spec preload_adjacent(Phoenix.LiveView.Socket.t(), String.t(), pos_integer()) ::
          Phoenix.LiveView.Socket.t()
  defp preload_adjacent(socket, series, number) do
    socket
    |> assign_async(:prev_chapter, fn ->
      {:ok, %{prev_chapter: Catalog.get_chapter(series, number - 1)}}
    end)
    |> assign_async(:next_chapter, fn ->
      {:ok, %{next_chapter: Catalog.get_chapter(series, number + 1)}}
    end)
  end

  # Returns the resolved next chapter (nil if loading or not available)
  @spec socket_next_chapter(map()) :: map() | nil
  defp socket_next_chapter(assigns) do
    case assigns[:next_chapter] do
      %Phoenix.LiveView.AsyncResult{ok?: true, result: result} -> result
      _ -> nil
    end
  end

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

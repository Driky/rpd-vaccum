defmodule RpdReaderWeb.SeriesLive do
  @moduledoc """
  Lists all available series (:index) or the chapter list for a single series (:show).

  The :index action renders an image card grid with a "recently read" compact row
  at the top. Cards show the cover image (or a gradient placeholder), chapter count,
  and an info icon that opens a detail modal.  Loading is paginated: 12 series are
  shown initially; an IntersectionObserver sentinel at the bottom triggers loading
  12 more rows when the last row enters the viewport.

  For the `:show` action, reading progress is loaded from the database and displayed
  next to each chapter. Users can toggle individual chapters as read/unread and use
  the "Continue reading" button to jump to the next unread chapter.
  """

  use RpdReaderWeb, :live_view

  alias RpdReader.Catalog
  alias RpdReader.Reading

  @per_page 12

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
    user = socket.assigns.current_scope.user
    all_series = Catalog.list_series()

    first_page = Enum.take(all_series, @per_page)
    has_more = length(all_series) > @per_page

    slug_to_series = Map.new(all_series, fn s -> {s.slug, s} end)

    recently_read =
      user.id
      |> Reading.recently_read_series(4)
      |> Enum.map(fn slug -> Map.get(slug_to_series, slug) end)
      |> Enum.reject(&is_nil/1)

    socket
    |> assign(:page_title, "RPD Reader")
    |> assign(:all_series, all_series)
    |> assign(:page, 1)
    |> assign(:has_more, has_more)
    |> assign(:recently_read, recently_read)
    |> assign(:modal_series, nil)
    |> stream(:series, first_page, reset: true, dom_id: fn s -> "series-#{s.slug}" end)
  end

  defp assign_chapter_list(socket, series_slug) do
    chapters = Catalog.list_chapters(series_slug)
    user = socket.assigns.current_scope.user
    meta = Catalog.get_series_meta(series_slug)
    {read_ids, next_chapter} = fetch_reading_progress(user, meta)

    socket
    |> assign(:page_title, (meta && meta.title) || series_slug)
    |> assign(:series_slug, series_slug)
    |> assign(:series_id, meta && meta.id)
    |> assign(:series_title, (meta && meta.title) || series_slug)
    |> assign(:synopsis, meta && meta.synopsis)
    |> assign(:cover_filename, meta && meta.cover_filename)
    |> assign(:series_format, meta && meta.format)
    |> assign(:chapters, chapters)
    |> assign(:read_ids, read_ids)
    |> assign(:next_chapter, next_chapter)
    |> assign(:is_admin, user.is_admin)
    |> assign(:confirm_delete_id, nil)
  end

  defp fetch_reading_progress(_user, nil), do: {MapSet.new(), %{volume: nil, number: 1}}

  defp fetch_reading_progress(user, meta) do
    read_ids = Reading.list_read_chapter_ids(user.id, meta.id)
    next_chapter = Reading.next_to_read(user.id, meta.id)
    {read_ids, next_chapter}
  end

  @impl Phoenix.LiveView
  def handle_event("load_more", _, socket) do
    next_page = socket.assigns.page + 1
    all_series = socket.assigns.all_series
    start = socket.assigns.page * @per_page
    next_batch = Enum.slice(all_series, start, @per_page)
    has_more = length(all_series) > next_page * @per_page

    socket =
      socket
      |> assign(:page, next_page)
      |> assign(:has_more, has_more)
      |> stream(:series, next_batch, dom_id: fn s -> "series-#{s.slug}" end)

    {:noreply, socket}
  end

  def handle_event("open_modal", %{"slug" => slug}, socket) do
    user = socket.assigns.current_scope.user
    series = Enum.find(socket.assigns.all_series, fn s -> s.slug == slug end)

    socket =
      if series do
        next_chapter = Reading.next_to_read(user.id, series.id)
        next_url = chapter_url(series.slug, next_chapter)

        assign(
          socket,
          :modal_series,
          series |> Map.put(:next_chapter, next_chapter) |> Map.put(:next_url, next_url)
        )
      else
        socket
      end

    {:noreply, socket}
  end

  def handle_event("close_modal", _, socket) do
    {:noreply, assign(socket, :modal_series, nil)}
  end

  @impl Phoenix.LiveView
  def handle_event("toggle_read", %{"chapter-id" => chapter_id_str}, socket) do
    chapter_id = String.to_integer(chapter_id_str)
    user = socket.assigns.current_scope.user
    series_id = socket.assigns.series_id

    read_ids =
      if MapSet.member?(socket.assigns.read_ids, chapter_id) do
        Reading.mark_unread(user.id, chapter_id)
        MapSet.delete(socket.assigns.read_ids, chapter_id)
      else
        Reading.mark_read(user.id, chapter_id)
        MapSet.put(socket.assigns.read_ids, chapter_id)
      end

    next_chapter =
      if series_id,
        do: Reading.next_to_read(user.id, series_id),
        else: %{volume: nil, number: 1}

    {:noreply, assign(socket, read_ids: read_ids, next_chapter: next_chapter)}
  end

  @impl Phoenix.LiveView
  def handle_event("delete_chapter", %{"chapter-id" => chapter_id_str}, socket) do
    chapter_id = String.to_integer(chapter_id_str)
    {:noreply, assign(socket, :confirm_delete_id, chapter_id)}
  end

  def handle_event("delete_chapter_cancel", _, socket) do
    {:noreply, assign(socket, :confirm_delete_id, nil)}
  end

  def handle_event("delete_chapter_confirm", %{"chapter-id" => chapter_id_str}, socket) do
    if socket.assigns.is_admin do
      chapter_id = String.to_integer(chapter_id_str)
      Catalog.delete_chapter(chapter_id)
      series_slug = socket.assigns.series_slug

      socket =
        socket
        |> assign(:confirm_delete_id, nil)
        |> assign_chapter_list(series_slug)

      {:noreply, socket}
    else
      {:noreply, socket}
    end
  end

  # ── Function components ───────────────────────────────────────────────────

  attr :series, :map, required: true

  defp series_card(assigns) do
    ~H"""
    <div class="group relative cursor-pointer rounded-lg transition-shadow duration-300 hover:shadow-[0_8px_30px_rgba(0,0,0,0.35)]">
      <div class="relative overflow-hidden rounded-lg aspect-[2/3]">
        <%!-- Full-card navigation link --%>
        <.link navigate={~p"/serie/#{@series.slug}"} class="absolute inset-0 z-0 block">
          <%!-- Cover image or gradient placeholder --%>
          <%= if @series.cover_filename do %>
            <img
              src={~p"/covers/#{@series.slug}"}
              alt={@series.title}
              width="200"
              height="300"
              loading="lazy"
              decoding="async"
              class="w-full h-full object-cover transition duration-500 ease-out group-hover:scale-[1.08] group-hover:brightness-[1.08]"
            />
          <% else %>
            <div
              class="w-full h-full transition-[filter] duration-500 ease-out group-hover:brightness-110"
              style={"background: linear-gradient(135deg, hsl(#{@series.cover_hue}deg 40% 25%), hsl(#{rem(@series.cover_hue + 40, 360)}deg 35% 15%))"}
            />
          <% end %>
          <%!-- Bottom gradient scrim + title --%>
          <div
            class="absolute bottom-0 left-0 right-0 p-2 sm:p-3"
            style="background: linear-gradient(to top, rgba(0,0,0,0.88) 0%, rgba(0,0,0,0.45) 55%, transparent 100%)"
          >
            <p
              class="text-white text-xs sm:text-sm font-semibold leading-tight line-clamp-2"
              style="text-shadow: 0 1px 3px rgba(0,0,0,0.6)"
            >
              {@series.title}
            </p>
          </div>
        </.link>
        <%!-- Chapter count badge: fixed 28px height, flex-centered, no pointer events --%>
        <div
          class="absolute top-2 left-2 z-10 pointer-events-none min-w-[1.75rem] h-7 flex items-center justify-center px-2 rounded-full text-xs font-semibold text-white opacity-80 group-hover:opacity-100 transition-opacity duration-300"
          style="background: rgba(0,0,0,0.55); backdrop-filter: blur(4px)"
        >
          {@series.chapter_count}
        </div>
        <%!-- Info icon: 28px circle, icon flex-centered, matches badge height --%>
        <button
          id={"info-#{@series.slug}"}
          phx-click="open_modal"
          phx-value-slug={@series.slug}
          class="absolute top-2 right-2 z-10 w-7 h-7 flex items-center justify-center rounded-full cursor-pointer opacity-70 group-hover:opacity-100 group-hover:scale-105 transition-[opacity,transform] duration-300"
          style="background: rgba(0,0,0,0.55); backdrop-filter: blur(4px)"
          aria-label={"More info about #{@series.title}"}
        >
          <.icon name="hero-information-circle" class="w-4 h-4 text-white" />
        </button>
      </div>
    </div>
    """
  end

  attr :series, :map, required: true

  defp series_modal(assigns) do
    ~H"""
    <div
      id="series-modal"
      class="fixed inset-0 z-50 flex items-end sm:items-center justify-center p-4"
      phx-window-keydown="close_modal"
      phx-key="Escape"
    >
      <%!-- Backdrop --%>
      <div
        class="absolute inset-0 bg-black/60"
        style="backdrop-filter: blur(4px)"
        phx-click="close_modal"
      />
      <%!-- Modal panel: flex column so hero is fixed and body scrolls --%>
      <div
        class="relative w-full max-w-lg rounded-2xl overflow-hidden shadow-2xl flex flex-col max-h-[85vh]"
        style="background-color: var(--reader-surface)"
      >
        <%!-- ── Hero header: cover image background + gradient fade ── --%>
        <div class="relative h-52 shrink-0 overflow-hidden">
          <%!-- Background: cover blurred and zoomed to fill the header --%>
          <%= if @series.cover_filename do %>
            <img
              src={"/covers/#{@series.slug}"}
              alt=""
              aria-hidden="true"
              class="absolute inset-0 w-full h-full object-cover scale-110 blur-sm"
            />
          <% else %>
            <div
              class="absolute inset-0 scale-110 blur-sm"
              style={"background: linear-gradient(135deg, hsl(#{@series.cover_hue}deg 50% 30%), hsl(#{rem(@series.cover_hue + 40, 360)}deg 45% 20%))"}
            />
          <% end %>
          <%!-- Gradient overlay: fades image into surface color at the bottom --%>
          <div
            class="absolute inset-0"
            style="background: linear-gradient(to bottom, rgba(0,0,0,0.2) 0%, var(--reader-surface) 100%)"
          />
          <%!-- X button: 40px circle, icon flex-centered --%>
          <button
            id="modal-close-btn"
            phx-click="close_modal"
            class="absolute top-4 right-4 z-10 w-10 h-10 flex items-center justify-center rounded-full transition-opacity hover:opacity-80"
            style="background: rgba(0,0,0,0.5)"
            aria-label="Close"
          >
            <.icon name="hero-x-mark" class="w-5 h-5 text-white" />
          </button>
          <%!-- Thumbnail + chapter count + title aligned to X button top --%>
          <div class="absolute top-4 left-6 right-16 flex gap-4 items-start">
            <%= if @series.cover_filename do %>
              <img
                src={~p"/covers/#{@series.slug}"}
                alt={@series.title}
                class="shrink-0 w-20 rounded-lg object-cover shadow-xl"
                style="height: 6.67rem"
              />
            <% else %>
              <div
                class="shrink-0 w-20 rounded-lg"
                style={"height: 6.67rem; background: linear-gradient(135deg, hsl(#{@series.cover_hue}deg 40% 25%), hsl(#{rem(@series.cover_hue + 40, 360)}deg 35% 15%))"}
              />
            <% end %>
            <div class="flex-1 min-w-0">
              <%!-- Chapter count badge: inline-flex centered --%>
              <div
                class="inline-flex items-center justify-center px-3 py-1 rounded-full text-xs font-semibold mb-2"
                style="background: rgba(255,255,255,0.15); color: var(--reader-fg)"
              >
                {@series.chapter_count} {if @series.chapter_count == 1,
                  do: "chapter",
                  else: "chapters"}
              </div>
              <h2
                class="text-xl font-bold leading-tight text-white"
                style="text-shadow: 0 1px 4px rgba(0,0,0,0.6)"
              >
                {@series.title}
              </h2>
            </div>
          </div>
        </div>
        <%!-- ── Body: synopsis + buttons (scrollable) ── --%>
        <div class="overflow-y-auto">
          <%!-- Synopsis --%>
          <%= if @series.synopsis do %>
            <div class="px-6 pt-5 pb-4">
              <p
                class="text-xs font-semibold uppercase tracking-widest mb-2"
                style="color: var(--reader-fg-muted)"
              >
                Synopsis
              </p>
              <p class="text-sm leading-relaxed" style="color: var(--reader-fg)">
                {@series.synopsis}
              </p>
            </div>
          <% else %>
            <div class="pt-4" />
          <% end %>
          <%!-- Genre tags --%>
          <%= if @series.genres != [] do %>
            <div class="px-6 pb-4 flex flex-wrap gap-1.5">
              <%= for g <- @series.genres do %>
                <span
                  class="text-xs px-2 py-0.5 rounded-full"
                  style="background-color: rgba(255,255,255,0.12); color: var(--reader-fg)"
                >
                  {g.name}
                </span>
              <% end %>
            </div>
          <% end %>
          <%!-- Action buttons --%>
          <div class="px-6 pb-6 flex flex-col gap-3">
            <.link
              navigate={@series.next_url}
              class="flex items-center justify-center gap-3 py-4 rounded-xl font-semibold text-white transition-opacity hover:opacity-90"
              style="background-color: rgba(128,128,128,0.25)"
            >
              <span>
                {if @series.next_chapter.number == 1 && is_nil(@series.next_chapter.volume),
                  do: "Start Reading",
                  else: "Continue Reading"}
              </span>
              <%!-- Chapter pill: inline-flex centered --%>
              <span
                class="inline-flex items-center justify-center px-2.5 py-1 rounded-full text-sm font-medium"
                style="background: rgba(0,0,0,0.4)"
              >
                {chapter_pill_label(@series.next_chapter)}
              </span>
            </.link>
            <.link
              navigate={~p"/serie/#{@series.slug}"}
              class="flex items-center justify-center py-4 rounded-xl font-semibold transition-opacity hover:opacity-80"
              style="background-color: rgba(128,128,128,0.12); color: var(--reader-fg)"
            >
              View Series
            </.link>
          </div>
        </div>
      </div>
    </div>
    """
  end

  # ── Render ────────────────────────────────────────────────────────────────

  @impl Phoenix.LiveView
  def render(%{live_action: :index} = assigns) do
    ~H"""
    <div class="min-h-screen" style="background-color: var(--reader-bg)">
      <div class="max-w-screen-xl mx-auto px-4 py-8">
        <%!-- Recently Read section --%>
        <section class="mb-10">
          <h2
            class="text-xs font-semibold uppercase tracking-widest mb-4"
            style="color: var(--reader-fg-muted)"
          >
            Recently Read
          </h2>
          <%= if @recently_read == [] do %>
            <p class="text-sm" style="color: var(--reader-fg-muted)">No chapters read yet.</p>
          <% else %>
            <div
              class="flex gap-3"
              style="overflow-x: auto; scrollbar-width: none; -webkit-overflow-scrolling: touch"
            >
              <%= for s <- @recently_read do %>
                <div class="shrink-0 w-[120px]">
                  <.series_card series={s} />
                </div>
              <% end %>
            </div>
          <% end %>
        </section>
        <%!-- All Series grid --%>
        <section>
          <h2
            class="text-xs font-semibold uppercase tracking-widest mb-4"
            style="color: var(--reader-fg-muted)"
          >
            All Series
          </h2>
          <div
            id="series-grid"
            phx-update="stream"
            class="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 gap-3 md:gap-4"
          >
            <div
              class="hidden only:block col-span-full rounded-lg p-8 text-center"
              style="background-color: var(--reader-surface); color: var(--reader-fg-muted)"
            >
              <p class="text-lg">No series found.</p>
              <p class="text-sm mt-2">
                Go to
                <.link
                  navigate={~p"/scrapper"}
                  class="hover:underline"
                  style="color: var(--reader-accent)"
                >
                  Scrapper
                </.link>
                to download your first series.
              </p>
            </div>
            <%= for {dom_id, s} <- @streams.series do %>
              <div id={dom_id}>
                <.series_card series={s} />
              </div>
            <% end %>
          </div>
          <%!-- IntersectionObserver sentinel: triggers load_more when visible --%>
          <%= if @has_more do %>
            <div id="series-sentinel" phx-hook="SeriesScroll" class="h-1 mt-2" />
          <% end %>
        </section>
      </div>
      <%!-- Detail modal --%>
      <%= if @modal_series do %>
        <.series_modal series={@modal_series} />
      <% end %>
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

        <%!-- Cover + title --%>
        <div class="flex items-start gap-5 mb-6">
          <%= if @cover_filename do %>
            <img
              src={~p"/covers/#{@series_slug}"}
              alt={@series_title}
              class="shrink-0 rounded-lg object-cover"
              style="width: 6rem; height: 8rem"
            />
          <% end %>
          <div>
            <h1 class="text-3xl font-bold" style="color: var(--reader-fg)">{@series_title}</h1>
          </div>
        </div>

        <%!-- Synopsis (auto-collapsed) --%>
        <%= if @synopsis do %>
          <details class="mb-6">
            <summary
              class="cursor-pointer text-sm font-medium select-none"
              style="color: var(--reader-fg-muted)"
            >
              Synopsis
            </summary>
            <p class="mt-2 text-sm leading-relaxed" style="color: var(--reader-fg-muted)">
              {@synopsis}
            </p>
          </details>
        <% end %>

        <%= if @chapters != [] do %>
          <div class="mb-6">
            <.link
              navigate={chapter_url(@series_slug, @next_chapter)}
              class="inline-flex items-center gap-2 px-4 py-2 rounded-lg text-sm font-medium transition-opacity hover:opacity-80"
              style="background-color: var(--reader-accent); color: #fff"
            >
              Continue reading → {chapter_pill_label(@next_chapter)}
            </.link>
          </div>
        <% end %>

        <%= if @chapters == [] do %>
          <p style="color: var(--reader-fg-muted)">No chapters found for this series.</p>
        <% else %>
          <div class="divide-y" style="border-color: var(--reader-border)">
            <%= for chapter <- @chapters do %>
              <%= if @is_admin && @confirm_delete_id == chapter.id do %>
                <div class="flex items-center py-3 px-2 gap-3">
                  <span class="flex-1 text-sm" style="color: var(--reader-fg)">
                    Delete <strong>{chapter.title}</strong>? This cannot be undone.
                  </span>
                  <button
                    phx-click="delete_chapter_cancel"
                    class="px-3 py-1 rounded text-sm transition-opacity hover:opacity-70"
                    style="background-color: var(--reader-surface); color: var(--reader-fg); border: 1px solid var(--reader-border)"
                  >
                    Cancel
                  </button>
                  <button
                    phx-click="delete_chapter_confirm"
                    phx-value-chapter-id={chapter.id}
                    class="px-3 py-1 rounded text-sm font-medium transition-opacity hover:opacity-70"
                    style="background-color: var(--reader-accent); color: #fff"
                  >
                    Delete
                  </button>
                </div>
              <% else %>
                <div class="flex items-center py-3 px-2 gap-3">
                  <button
                    phx-click="toggle_read"
                    phx-value-chapter-id={chapter.id}
                    class="shrink-0 w-6 h-6 rounded-full border flex items-center justify-center transition-colors hover:opacity-80"
                    style={"border-color: var(--reader-border); #{if MapSet.member?(@read_ids, chapter.id), do: "background-color: var(--reader-accent); color: #fff", else: "background-color: transparent; color: transparent"}"}
                    title={
                      if MapSet.member?(@read_ids, chapter.id),
                        do: "Mark unread",
                        else: "Mark read"
                    }
                  >
                    ✓
                  </button>
                  <.link
                    navigate={chapter_url(@series_slug, chapter)}
                    class="flex items-center flex-1 min-w-0 hover:opacity-80 transition-opacity"
                  >
                    <span class="w-12 text-sm shrink-0" style="color: var(--reader-fg-muted)">
                      {chapter_label(chapter)}
                    </span>
                    <span style={"color: var(--reader-fg)#{if MapSet.member?(@read_ids, chapter.id), do: "; opacity: 0.5", else: ""}"}>
                      {chapter.title}
                    </span>
                  </.link>
                  <%= if @is_admin do %>
                    <button
                      phx-click="delete_chapter"
                      phx-value-chapter-id={chapter.id}
                      class="shrink-0 w-7 h-7 flex items-center justify-center rounded transition-opacity hover:opacity-70"
                      style="color: var(--reader-fg-muted)"
                      aria-label={"Delete chapter #{chapter_label(chapter)}"}
                    >
                      <.icon name="hero-trash" class="w-4 h-4" />
                    </button>
                  <% end %>
                </div>
              <% end %>
            <% end %>
          </div>
        <% end %>
      </div>
    </div>
    """
  end

  # ── Private helpers ───────────────────────────────────────────────────────

  # Build the chapter URL for a chapter map or next_chapter map.
  # chapter_summary: %{number, volume_number: nil | integer}
  # next_to_read result: %{number, volume: nil | integer}
  @spec chapter_url(String.t(), map()) :: String.t()
  defp chapter_url(series_slug, %{volume_number: nil, number: n}),
    do: ~p"/serie/#{series_slug}/#{n}"

  defp chapter_url(series_slug, %{volume_number: vol, number: n}) when not is_nil(vol),
    do: ~p"/serie/#{series_slug}/volume/#{vol}/chapter/#{n}"

  defp chapter_url(series_slug, %{volume: nil, number: n}),
    do: ~p"/serie/#{series_slug}/#{n}"

  defp chapter_url(series_slug, %{volume: vol, number: n}) when not is_nil(vol),
    do: ~p"/serie/#{series_slug}/volume/#{vol}/chapter/#{n}"

  @spec chapter_pill_label(map()) :: String.t()
  defp chapter_pill_label(%{volume: nil, number: n}), do: "Ch. #{n}"
  defp chapter_pill_label(%{volume: v, number: n}) when not is_nil(v), do: "Vol #{v} Ch #{n}"
  defp chapter_pill_label(%{volume_number: nil, number: n}), do: "Ch. #{n}"

  defp chapter_pill_label(%{volume_number: v, number: n}) when not is_nil(v),
    do: "Vol #{v} Ch #{n}"

  @spec chapter_label(map()) :: String.t()
  defp chapter_label(%{volume_number: nil, number: n}), do: to_string(n)
  defp chapter_label(%{volume_number: v, number: n}) when not is_nil(v), do: "#{v}.#{n}"
end

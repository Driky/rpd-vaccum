defmodule RpdReaderWeb.SeriesIndexLive do
  @moduledoc """
  Series grid page (`:index` action).

  Renders an image card grid with a "recently read" compact row at the top.
  Cards show the cover image (or a gradient placeholder), chapter count, and
  an info icon that opens a detail modal. Loading is paginated: 12 series are
  shown initially; an IntersectionObserver sentinel at the bottom triggers
  loading 12 more rows when the last row enters the viewport.
  """

  use RpdReaderWeb, :live_view

  import RpdReaderWeb.SeriesComponents

  alias RpdReader.Catalog
  alias RpdReader.Reading

  @per_page 12

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, socket}
  end

  @impl Phoenix.LiveView
  def handle_params(_params, _uri, socket) do
    {:noreply, assign_series_list(socket)}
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
  def render(assigns) do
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

  # ── Private ───────────────────────────────────────────────────────────────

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
end

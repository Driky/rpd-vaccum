defmodule RpdReaderWeb.SeriesComponents do
  @moduledoc """
  Shared function components for series-related LiveViews.

  Provides the `series_card/1` grid card and `series_modal/1` detail modal,
  plus the URL/label helpers used by both `SeriesIndexLive` and
  `SeriesShowLive`.
  """

  use RpdReaderWeb, :html

  @doc "Renders a cover-image card for a series in the grid."
  attr :series, :map, required: true

  def series_card(assigns) do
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

  @doc "Renders the detail modal for a series (shown when an info icon is clicked)."
  attr :series, :map, required: true

  def series_modal(assigns) do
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

  @doc "Builds the chapter URL for a chapter or next_chapter map."
  @spec chapter_url(String.t(), map()) :: String.t()
  def chapter_url(series_slug, %{volume_number: nil, number: n}),
    do: ~p"/serie/#{series_slug}/#{n}"

  def chapter_url(series_slug, %{volume_number: vol, number: n}) when not is_nil(vol),
    do: ~p"/serie/#{series_slug}/volume/#{vol}/chapter/#{n}"

  def chapter_url(series_slug, %{volume: nil, number: n}),
    do: ~p"/serie/#{series_slug}/#{n}"

  def chapter_url(series_slug, %{volume: vol, number: n}) when not is_nil(vol),
    do: ~p"/serie/#{series_slug}/volume/#{vol}/chapter/#{n}"

  @doc "Formats a chapter map as a short pill label (e.g. `Ch. 3` or `Vol 1 Ch 3`)."
  @spec chapter_pill_label(map()) :: String.t()
  def chapter_pill_label(%{volume: nil, number: n}), do: "Ch. #{n}"
  def chapter_pill_label(%{volume: v, number: n}) when not is_nil(v), do: "Vol #{v} Ch #{n}"
  def chapter_pill_label(%{volume_number: nil, number: n}), do: "Ch. #{n}"

  def chapter_pill_label(%{volume_number: v, number: n}) when not is_nil(v),
    do: "Vol #{v} Ch #{n}"

  @doc "Formats a chapter map as a short label (e.g. `3` or `1.3` for volumed chapters)."
  @spec chapter_label(map()) :: String.t()
  def chapter_label(%{volume_number: nil, number: n}), do: to_string(n)
  def chapter_label(%{volume_number: v, number: n}) when not is_nil(v), do: "#{v}.#{n}"
end

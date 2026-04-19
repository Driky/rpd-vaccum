defmodule RpdReaderWeb.SeriesShowLive do
  @moduledoc """
  Chapter list page for a single series (`:show` action).

  Loads reading progress from the database and displays it next to each
  chapter. Users can toggle individual chapters as read/unread and use the
  "Continue reading" button to jump to the next unread chapter.
  """

  use RpdReaderWeb, :live_view

  import RpdReaderWeb.SeriesComponents

  alias RpdReader.Catalog
  alias RpdReader.Reading

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, socket}
  end

  @impl Phoenix.LiveView
  def handle_params(params, _uri, socket) do
    {:noreply, assign_chapter_list(socket, params["series"])}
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

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div class="min-h-screen" style="background-color: var(--reader-bg)">
      <div class="max-w-2xl mx-auto px-4 py-10">

        <%!-- Back nav --%>
        <div class="mb-10">
          <.link
            navigate={~p"/"}
            class="inline-flex items-center gap-1.5 text-xs font-semibold uppercase tracking-widest transition-opacity hover:opacity-60"
            style="color: var(--reader-fg-muted); text-decoration: none"
          >
            ← Library
          </.link>
        </div>

        <%!-- Cover + title header --%>
        <div
          class="flex items-end gap-5 mb-8 pb-7"
          style="border-bottom: 1px solid var(--reader-border)"
        >
          <%= if @cover_filename do %>
            <img
              src={~p"/covers/#{@series_slug}"}
              alt={@series_title}
              class="shrink-0 rounded object-cover"
              style="width: 4.5rem; height: 6.125rem; box-shadow: 0 4px 20px rgba(0,0,0,0.18)"
            />
          <% end %>
          <div class="flex-1 min-w-0">
            <p
              class="text-xs font-semibold uppercase tracking-widest mb-1.5"
              style="color: var(--reader-fg-muted)"
            >
              Series
            </p>
            <h1
              class="font-bold leading-tight"
              style="color: var(--reader-fg); font-size: 1.625rem; letter-spacing: -0.025em"
            >
              {@series_title}
            </h1>
          </div>
        </div>

        <%!-- Synopsis --%>
        <%= if @synopsis do %>
          <details class="mb-7">
            <summary
              class="cursor-pointer text-xs font-semibold uppercase tracking-widest select-none transition-opacity hover:opacity-70"
              style="color: var(--reader-fg-muted)"
            >
              Synopsis
            </summary>
            <p
              class="mt-3 text-sm leading-relaxed"
              style="color: var(--reader-fg-muted); border-left: 2px solid var(--reader-border); padding-left: 0.875rem; margin-left: 0.125rem"
            >
              {@synopsis}
            </p>
          </details>
        <% end %>

        <%!-- Continue reading --%>
        <%= if @chapters != [] do %>
          <.link
            navigate={chapter_url(@series_slug, @next_chapter)}
            class="flex items-center justify-between mb-8 px-5 py-4 rounded-xl font-semibold text-white transition-opacity hover:opacity-90"
            style="background-color: var(--reader-accent)"
          >
            <span style="font-size: 0.9375rem">Continue reading</span>
            <span style="font-family: 'JetBrains Mono', monospace; font-size: 0.8rem; background: rgba(0,0,0,0.2); padding: 0.25rem 0.75rem; border-radius: 0.375rem; letter-spacing: 0.02em">
              {chapter_pill_label(@next_chapter)}
            </span>
          </.link>
        <% end %>

        <%!-- Chapter list --%>
        <%= if @chapters == [] do %>
          <p class="text-sm" style="color: var(--reader-fg-muted)">
            No chapters found for this series.
          </p>
        <% else %>
          <div>
            <%= for chapter <- @chapters do %>
              <%= if Map.get(chapter, :missing) do %>
                <%!-- Missing chapter placeholder --%>
                <div
                  class="flex items-center gap-3 px-1 py-3"
                  style="border-bottom: 1px dashed var(--reader-border)"
                  aria-label={"Missing chapter #{chapter.number}"}
                >
                  <span class="shrink-0 w-5 h-5" aria-hidden="true" />
                  <span
                    class="shrink-0 tabular-nums"
                    style="font-family: 'JetBrains Mono', monospace; font-size: 0.6875rem; min-width: 2.75rem; text-align: right; color: var(--reader-fg-muted); opacity: 0.35"
                  >
                    {chapter.number}
                  </span>
                  <span
                    class="text-xs font-semibold uppercase tracking-widest"
                    style="color: var(--reader-fg-muted); opacity: 0.4; letter-spacing: 0.12em"
                  >
                    · · · Missing · · ·
                  </span>
                </div>
              <% else %>
                <%!-- Inline delete confirmation --%>
                <%= if @is_admin && @confirm_delete_id == chapter.id do %>
                  <div
                    class="flex items-center gap-3 px-1 py-3"
                    style="border-bottom: 1px solid var(--reader-border)"
                  >
                    <span class="flex-1 text-sm" style="color: var(--reader-fg)">
                      Delete <strong>{chapter.title}</strong>? This cannot be undone.
                    </span>
                    <button
                      phx-click="delete_chapter_cancel"
                      class="px-3 py-1.5 rounded text-xs font-medium transition-opacity hover:opacity-70"
                      style="background-color: var(--reader-surface); color: var(--reader-fg); border: 1px solid var(--reader-border)"
                    >
                      Cancel
                    </button>
                    <button
                      phx-click="delete_chapter_confirm"
                      phx-value-chapter-id={chapter.id}
                      class="px-3 py-1.5 rounded text-xs font-medium transition-opacity hover:opacity-70"
                      style="background-color: #fca5a5; color: #7f1d1d"
                    >
                      Delete
                    </button>
                  </div>
                <% else %>
                  <%!-- Normal chapter row --%>
                  <div
                    class="flex items-center gap-3 px-1 py-3.5"
                    style="border-bottom: 1px solid var(--reader-border)"
                  >
                    <%!-- Read toggle --%>
                    <button
                      phx-click="toggle_read"
                      phx-value-chapter-id={chapter.id}
                      class="shrink-0 w-5 h-5 rounded-full border flex items-center justify-center transition-all duration-150 hover:scale-110"
                      style={"flex-shrink: 0; #{if MapSet.member?(@read_ids, chapter.id), do: "background-color: var(--reader-accent); border-color: var(--reader-accent); color: #fff", else: "background-color: transparent; border-color: var(--reader-border); color: transparent"}"}
                      title={
                        if MapSet.member?(@read_ids, chapter.id),
                          do: "Mark unread",
                          else: "Mark read"
                      }
                      aria-label={
                        if MapSet.member?(@read_ids, chapter.id),
                          do: "Mark unread",
                          else: "Mark read"
                      }
                    >
                      <span style="font-size: 0.625rem; font-weight: 800; line-height: 1">✓</span>
                    </button>

                    <%!-- Chapter number --%>
                    <span
                      class="shrink-0 tabular-nums"
                      style={"font-family: 'JetBrains Mono', monospace; font-size: 0.6875rem; min-width: 2.75rem; text-align: right; #{if MapSet.member?(@read_ids, chapter.id), do: "color: var(--reader-accent); opacity: 0.5", else: "color: var(--reader-fg-muted)"}"}
                    >
                      {chapter_label(chapter)}
                    </span>

                    <%!-- Title link --%>
                    <.link
                      navigate={chapter_url(@series_slug, chapter)}
                      class="flex-1 min-w-0 transition-opacity hover:opacity-70"
                    >
                      <span style={"font-size: 0.9375rem; #{if MapSet.member?(@read_ids, chapter.id), do: "color: var(--reader-fg); opacity: 0.38", else: "color: var(--reader-fg)"}"}>
                        {chapter.title}
                      </span>
                    </.link>

                    <%!-- Admin delete --%>
                    <%= if @is_admin do %>
                      <button
                        phx-click="delete_chapter"
                        phx-value-chapter-id={chapter.id}
                        class="shrink-0 w-7 h-7 flex items-center justify-center rounded transition-opacity hover:opacity-70"
                        style="color: var(--reader-fg-muted); opacity: 0.45"
                        aria-label={"Delete chapter #{chapter_label(chapter)}"}
                      >
                        <.icon name="hero-trash" class="w-4 h-4" />
                      </button>
                    <% end %>
                  </div>
                <% end %>
              <% end %>
            <% end %>
          </div>
        <% end %>
      </div>
    </div>
    """
  end

  # ── Private ───────────────────────────────────────────────────────────────

  defp assign_chapter_list(socket, series_slug) do
    chapters = Catalog.list_chapters_with_gaps(series_slug)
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
end

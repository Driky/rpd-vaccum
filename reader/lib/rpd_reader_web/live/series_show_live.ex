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
              <%= if Map.get(chapter, :missing) do %>
                <div class="flex items-center py-3 px-2 gap-3" aria-label={"Missing chapter #{chapter.number}"}>
                  <span
                    class="shrink-0 w-6 h-6 rounded-full border flex items-center justify-center"
                    style="border-color: var(--reader-border); background-color: transparent; color: transparent"
                    aria-hidden="true"
                  >
                  </span>
                  <span class="flex items-center flex-1 min-w-0">
                    <span class="w-12 text-sm shrink-0" style="color: var(--reader-fg-muted)">
                      {chapter.number}
                    </span>
                    <span class="text-sm italic" style="color: var(--reader-fg-muted)">
                      Missing
                    </span>
                  </span>
                </div>
              <% else %>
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

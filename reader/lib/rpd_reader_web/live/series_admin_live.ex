defmodule RpdReaderWeb.SeriesAdminLive do
  @moduledoc """
  Admin series list shell (placeholder).

  Serves as the landing page for the `/admin/series` namespace. Content
  from `SeriesManagementLive` will move here in a subsequent change.
  """

  use RpdReaderWeb, :live_view

  @impl Phoenix.LiveView
  @spec mount(map(), map(), Phoenix.LiveView.Socket.t()) ::
          {:ok, Phoenix.LiveView.Socket.t()}
  def mount(_params, _session, socket) do
    {:ok, assign(socket, :page_title, "Series Admin")}
  end

  @impl Phoenix.LiveView
  @spec handle_params(map(), String.t(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_params(_params, _uri, socket) do
    {:noreply, socket}
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div class="max-w-4xl mx-auto px-4 py-8">
      <h1 class="text-2xl font-semibold mb-4" style="color: var(--reader-fg)">Series Admin</h1>
      <.link navigate={~p"/"} style="color: var(--reader-accent)">Back to library</.link>
    </div>
    """
  end
end

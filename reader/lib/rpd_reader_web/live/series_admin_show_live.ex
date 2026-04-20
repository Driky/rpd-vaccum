defmodule RpdReaderWeb.SeriesAdminShowLive do
  @moduledoc """
  Admin series detail shell (placeholder).

  Renders a minimal page for `/admin/series/:slug`. Content will be
  added in a subsequent change.
  """

  use RpdReaderWeb, :live_view

  @impl Phoenix.LiveView
  @spec mount(map(), map(), Phoenix.LiveView.Socket.t()) ::
          {:ok, Phoenix.LiveView.Socket.t()}
  def mount(_params, _session, socket) do
    {:ok, socket}
  end

  @impl Phoenix.LiveView
  @spec handle_params(map(), String.t(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_params(%{"slug" => slug}, _uri, socket) do
    {:noreply,
     socket
     |> assign(:page_title, "Admin — #{slug}")
     |> assign(:slug, slug)}
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div class="max-w-4xl mx-auto px-4 py-8">
      <h1 class="text-2xl font-semibold mb-4" style="color: var(--reader-fg)">{@slug}</h1>
      <.link navigate={~p"/admin/series"} style="color: var(--reader-accent)">
        Back to series admin
      </.link>
    </div>
    """
  end
end

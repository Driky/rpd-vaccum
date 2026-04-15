defmodule RpdReaderWeb.AdminComponents do
  @moduledoc """
  Shared function components and formatting helpers for admin LiveViews.

  Provides:
  - `log_viewer/1` — scrollable live log panel with auto-scroll and running cursor
  - `format_datetime/1` — formats a `DateTime` or `NaiveDateTime` as `"YYYY-MM-DD HH:MM:SS"`
  - `format_date/1` — formats a `DateTime` as `"YYYY-MM-DD"`
  """

  use RpdReaderWeb, :html

  @doc """
  Renders a scrollable monospace log panel.

  Accepts:
  - `log` — list of strings, one per line
  - `status` — `:running` or `{:done, :ok | :error}`; shows a blinking cursor while `:running`
  - `id` — HTML element id (required for the auto-scroll hook)

  Includes a colocated `.ScrollBottom` hook that auto-scrolls to the bottom on update.
  """
  attr :id, :string, required: true
  attr :log, :list, required: true
  attr :status, :any, required: true

  def log_viewer(assigns) do
    ~H"""
    <div
      id={@id}
      class="mb-4 rounded-lg p-3 overflow-y-auto text-xs font-mono"
      style="background-color: var(--reader-bg); color: var(--reader-fg-muted); max-height: 16rem"
      phx-hook=".ScrollBottom"
      phx-update="replace"
    >
      <%= for line <- @log do %>
        <div>{line}</div>
      <% end %>
      <%= if @status == :running do %>
        <div class="animate-pulse" style="color: var(--reader-accent)">▌</div>
      <% end %>
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".ScrollBottom">
      export default {
        updated() { this.el.scrollTop = this.el.scrollHeight; }
      }
    </script>
    """
  end

  @doc """
  Formats a `DateTime`, `NaiveDateTime`, or `nil` as `"YYYY-MM-DD HH:MM:SS"`.

  Returns `"—"` for `nil`.
  """
  @spec format_datetime(DateTime.t() | NaiveDateTime.t() | nil) :: String.t()
  def format_datetime(nil), do: "—"

  def format_datetime(%DateTime{} = dt) do
    Calendar.strftime(dt, "%Y-%m-%d %H:%M:%S")
  end

  def format_datetime(%NaiveDateTime{} = ndt) do
    Calendar.strftime(ndt, "%Y-%m-%d %H:%M:%S")
  end

  @doc """
  Formats a `DateTime` or `nil` as `"YYYY-MM-DD"` (date only).

  Returns `"—"` for `nil`.
  """
  @spec format_date(DateTime.t() | nil) :: String.t()
  def format_date(nil), do: "—"

  def format_date(%DateTime{} = dt) do
    Calendar.strftime(dt, "%Y-%m-%d")
  end
end

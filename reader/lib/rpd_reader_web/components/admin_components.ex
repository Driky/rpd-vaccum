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
  - `log` — list of maps `%{level: String.t(), message: String.t()}`, one entry per line.
    Each entry is rendered with a `›` prefix and a level-appropriate colour:
    blue for `info`, green for `success`, amber for `warn`, red for `error`.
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
      style="background-color: var(--reader-bg); max-height: 16rem"
      phx-hook=".ScrollBottom"
      phx-update="replace"
    >
      <%= for entry <- @log do %>
        <div style={"color: #{level_color(entry.level)}"}>
          <span aria-hidden="true">›</span>{" "}{entry.message}
        </div>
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

  @spec level_color(String.t()) :: String.t()
  defp level_color("success"), do: "#22c55e"
  defp level_color("warn"), do: "#f59e0b"
  defp level_color("error"), do: "#ef4444"
  defp level_color(_), do: "#3b82f6"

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

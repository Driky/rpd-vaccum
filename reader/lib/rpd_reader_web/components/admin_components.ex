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
  Renders a job selector + log panel for multi-job tracking in admin LiveViews.

  Expects the parent LiveView to handle a `"select_job"` event (the `<select>`
  emits `phx-change="select_job"` with `name="job_id"`).

  Accepts:
  - `id` — HTML element id forwarded to the inner `log_viewer`
  - `active_jobs` — list of `%{id, label, log, status}` maps
  - `selected_job_id` — id of the currently selected job (may be `nil`)
  """
  attr :id, :string, required: true
  attr :active_jobs, :list, required: true
  attr :selected_job_id, :any, required: true

  def job_log_viewer(assigns) do
    selected = Enum.find(assigns.active_jobs, fn j -> j.id == assigns.selected_job_id end)

    assigns =
      assigns
      |> assign(:selected_log, (selected && selected.log) || [])
      |> assign(:selected_status, (selected && selected.status) || :idle)

    ~H"""
    <div
      class="mb-6 rounded-lg p-4"
      style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
    >
      <div class="flex items-center gap-3 mb-3">
        <label class="text-sm font-medium shrink-0" style="color: var(--reader-fg)">
          Active job:
        </label>
        <select
          phx-change="select_job"
          name="job_id"
          class="text-sm rounded px-2 py-1 border"
          style="background-color: var(--reader-bg); color: var(--reader-fg); border-color: var(--reader-border)"
        >
          <%= for job <- @active_jobs do %>
            <option value={job.id} selected={job.id == @selected_job_id}>
              {job.label}
            </option>
          <% end %>
        </select>
      </div>
      <.log_viewer id={@id} log={@selected_log} status={@selected_status} />
    </div>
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

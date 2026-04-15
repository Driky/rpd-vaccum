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

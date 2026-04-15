defmodule RpdReaderWeb.AdminComponents do
  @moduledoc """
  Shared function components and formatting helpers for admin LiveViews.

  Provides:
  - `log_viewer/1` — scrollable live log panel with auto-scroll and running cursor
  - `format_datetime/1` — formats a `DateTime` or `NaiveDateTime` as `"YYYY-MM-DD HH:MM:SS"`
  - `format_date/1` — formats a `DateTime` as `"YYYY-MM-DD"`
  """

  use RpdReaderWeb, :html
end

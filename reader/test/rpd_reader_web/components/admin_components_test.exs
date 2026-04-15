defmodule RpdReaderWeb.AdminComponentsTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest
  import RpdReaderWeb.AdminComponents

  # ── format_datetime/1 ─────────────────────────────────────────────────────

  describe "format_datetime/1" do
    test "formats a DateTime as YYYY-MM-DD HH:MM:SS" do
      dt = ~U[2024-03-15 10:30:45Z]
      assert format_datetime(dt) == "2024-03-15 10:30:45"
    end

    test "formats a NaiveDateTime as YYYY-MM-DD HH:MM:SS" do
      ndt = ~N[2024-03-15 10:30:45]
      assert format_datetime(ndt) == "2024-03-15 10:30:45"
    end

    test "returns em-dash for nil" do
      assert format_datetime(nil) == "—"
    end
  end

  # ── format_date/1 ─────────────────────────────────────────────────────────

  describe "format_date/1" do
    test "formats a DateTime as YYYY-MM-DD" do
      dt = ~U[2024-03-15 10:30:45Z]
      assert format_date(dt) == "2024-03-15"
    end

    test "returns em-dash for nil" do
      assert format_date(nil) == "—"
    end
  end
end

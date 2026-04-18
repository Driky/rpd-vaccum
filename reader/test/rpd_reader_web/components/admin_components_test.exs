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

  # ── log_viewer/1 ──────────────────────────────────────────────────────────

  describe "log_viewer/1" do
    test "shows blinking cursor while running" do
      html = render_component(&log_viewer/1, log: [], status: :running, id: "test-log")
      assert html =~ "animate-pulse"
    end

    test "does not show cursor when done" do
      html = render_component(&log_viewer/1, log: [], status: {:done, :ok}, id: "test-log")
      refute html =~ "animate-pulse"
    end

    test "renders all log entry messages" do
      html =
        render_component(&log_viewer/1,
          log: [
            %{level: "info", message: "Line 1"},
            %{level: "success", message: "Line 2"}
          ],
          status: {:done, :ok},
          id: "test-log"
        )

      assert html =~ "Line 1"
      assert html =~ "Line 2"
    end

    test "renders › prefix for each entry" do
      html =
        render_component(&log_viewer/1,
          log: [%{level: "info", message: "Some message"}],
          status: :idle,
          id: "test-log"
        )

      assert html =~ "›"
    end

    test "info entries rendered with blue color" do
      html =
        render_component(&log_viewer/1,
          log: [%{level: "info", message: "info msg"}],
          status: :idle,
          id: "test-log"
        )

      assert html =~ "#3b82f6"
    end

    test "success entries rendered with green color" do
      html =
        render_component(&log_viewer/1,
          log: [%{level: "success", message: "success msg"}],
          status: :idle,
          id: "test-log"
        )

      assert html =~ "#22c55e"
    end

    test "warn entries rendered with amber color" do
      html =
        render_component(&log_viewer/1,
          log: [%{level: "warn", message: "warn msg"}],
          status: :idle,
          id: "test-log"
        )

      assert html =~ "#f59e0b"
    end

    test "error entries rendered with red color" do
      html =
        render_component(&log_viewer/1,
          log: [%{level: "error", message: "error msg"}],
          status: :idle,
          id: "test-log"
        )

      assert html =~ "#ef4444"
    end
  end
end

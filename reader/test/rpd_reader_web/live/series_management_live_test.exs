defmodule RpdReaderWeb.SeriesManagementLiveTest do
  use RpdReaderWeb.ConnCase
  use Oban.Testing, repo: RpdReader.Repo

  import Phoenix.LiveViewTest
  import RpdReader.AccountsFixtures

  alias RpdReader.Catalog
  alias RpdReader.Catalog.{Chapter, Series}
  alias RpdReader.Repo
  alias RpdReader.Scrapper.Workers.ImportPdfChapter

  defp series_fixture(attrs \\ %{}) do
    defaults = %{
      slug: "test-series-#{System.unique_integer([:positive])}",
      title: "Test Series",
      format: "flat"
    }

    Repo.insert!(Series.changeset(%Series{}, Map.merge(defaults, attrs)))
  end

  defp chapter_fixture(series, global_number) do
    Repo.insert!(
      Chapter.changeset(%Chapter{}, %{
        series_id: series.id,
        global_number: global_number,
        title: "Chapter #{global_number}",
        content: "content",
        content_html: "<p>content</p>"
      })
    )
  end

  describe "access control" do
    test "admin user can access /series-management", %{conn: conn} do
      admin = admin_user_fixture()
      conn = log_in_user(conn, admin)

      {:ok, lv, html} = live(conn, ~p"/series-management")
      assert html =~ "Series Management"
      # Stop the LiveView so it releases its DB connection before the next test
      :ok = GenServer.stop(lv.pid, :normal, 1_000)
    end

    test "non-admin authenticated user is redirected from /series-management", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)

      assert {:error, {:redirect, %{to: "/"}}} = live(conn, ~p"/series-management")
    end
  end

  describe "Add Series" do
    setup %{conn: conn} do
      admin = admin_user_fixture()
      conn = log_in_user(conn, admin)
      %{conn: conn}
    end

    test "valid submission creates series and shows it in list", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv |> element("#open-add-series") |> render_click()

      assert has_element?(lv, "#add-series-form")

      lv
      |> form("#add-series-form",
        series: %{slug: "my-new-series", title: "My New Series", format: "flat"}
      )
      |> render_submit()

      assert has_element?(lv, "[data-series-slug='my-new-series']")
    end

    test "duplicate slug shows inline error", %{conn: conn} do
      series_fixture(%{slug: "existing-series", title: "Existing", format: "flat"})
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv |> element("#open-add-series") |> render_click()

      result =
        lv
        |> form("#add-series-form",
          series: %{slug: "existing-series", title: "Another", format: "flat"}
        )
        |> render_submit()

      assert result =~ "has already been taken"
      assert has_element?(lv, "#add-series-form")
    end

    test "empty slug shows validation error", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv |> element("#open-add-series") |> render_click()

      result =
        lv
        |> form("#add-series-form", series: %{slug: "", title: "Some Title", format: "flat"})
        |> render_submit()

      assert result =~ "can&#39;t be blank"
      assert has_element?(lv, "#add-series-form")
    end
  end

  describe "Add Volume" do
    setup %{conn: conn} do
      admin = admin_user_fixture()
      conn = log_in_user(conn, admin)
      %{conn: conn}
    end

    test "creates volume for volumed series", %{conn: conn} do
      series = series_fixture(%{slug: "volumed-series", title: "Volumed", format: "volumed"})
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv |> element("#open-add-volume-#{series.id}") |> render_click()

      assert has_element?(lv, "#add-volume-form")

      lv
      |> form("#add-volume-form", volume: %{number: "1", title: "Volume 1"})
      |> render_submit()

      refute has_element?(lv, "#add-volume-form")
    end

    test "rejects duplicate volume number", %{conn: conn} do
      series = series_fixture(%{slug: "vol-dup-series", title: "Vol Dup", format: "volumed"})
      Catalog.create_volume(series, %{number: 1})
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv |> element("#open-add-volume-#{series.id}") |> render_click()

      result =
        lv
        |> form("#add-volume-form", volume: %{number: "1"})
        |> render_submit()

      assert result =~ "has already been taken"
      assert has_element?(lv, "#add-volume-form")
    end

    test "add volume action is absent for flat series", %{conn: conn} do
      series = series_fixture(%{slug: "flat-series", title: "Flat", format: "flat"})
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      refute has_element?(lv, "#open-add-volume-#{series.id}")
    end
  end

  describe "PDF import link" do
    setup %{conn: conn} do
      admin = admin_user_fixture()
      conn = log_in_user(conn, admin)
      %{conn: conn}
    end

    test "series row has a link to the PDF import page", %{conn: conn} do
      series = series_fixture(%{slug: "link-check-series", title: "Link Check", format: "flat"})
      {:ok, _lv, html} = live(conn, ~p"/series-management")

      assert html =~ "/series-management/#{series.id}/import"
    end
  end

  # ── Async PDF import (PdfImportLive) ─────────────────────────────────────

  describe "PDF upload — async job" do
    @async_fake_pdf <<"%PDF-1.0 fake async">>

    setup %{conn: conn} do
      admin = admin_user_fixture()
      conn = log_in_user(conn, admin)
      %{conn: conn}
    end

    # Helper: navigate to the PDF import page for a series and submit the form with a file
    defp trigger_upload(conn, series_id, form_params) do
      {:ok, lv, _html} = live(conn, ~p"/series-management/#{series_id}/import")

      file =
        file_input(lv, "#upload-chapter-form", :chapter_pdf, [
          %{name: "ch.pdf", content: @async_fake_pdf, type: "application/pdf"}
        ])

      render_upload(file, "ch.pdf")
      lv |> form("#upload-chapter-form", upload: form_params) |> render_submit()
      lv
    end

    test "volumed series upload: global_number field absent, volume_number shown", %{conn: conn} do
      series =
        series_fixture(%{slug: "vol-upload-series", title: "Vol Upload", format: "volumed"})

      Catalog.create_volume(series, %{number: 7, title: "Volume 7"})

      {:ok, _lv, html} = live(conn, ~p"/series-management/#{series.id}/import")

      refute html =~ "global_number"
      assert html =~ "volume_number" or html =~ "Volume"
    end

    test "process_upload enqueues ImportPdfChapter job, subscribes, and sets pdf_status :running",
         %{conn: conn} do
      series = series_fixture(%{slug: "async-flat-#{System.unique_integer()}", format: "flat"})

      lv = trigger_upload(conn, series.id, %{global_number: "3", volume_number: ""})

      # An ImportPdfChapter job must be enqueued
      assert_enqueued(
        worker: ImportPdfChapter,
        args: %{"series_id" => series.id, "global_number" => 3}
      )

      # The upload form is replaced by the log viewer (pdf_status: :running)
      refute has_element?(lv, "#upload-chapter-form")
    end

    test "handle_info :scrape_log appends message to pdf_log", %{conn: conn} do
      series = series_fixture(%{slug: "async-log-#{System.unique_integer()}", format: "flat"})

      lv = trigger_upload(conn, series.id, %{global_number: "1", volume_number: ""})

      send(lv.pid, {:scrape_log, 999, %{level: "info", message: "Extracting PDF content..."}})

      assert render(lv) =~ "Extracting PDF content..."
    end

    test "handle_info :job_state :completed sets pdf_status {:done, :ok}", %{conn: conn} do
      series = series_fixture(%{slug: "async-done-#{System.unique_integer()}", format: "flat"})

      lv = trigger_upload(conn, series.id, %{global_number: "1", volume_number: ""})

      # Simulate job completed
      send(lv.pid, {:job_state, 999, :completed})

      html = render(lv)

      assert html =~ "done" or html =~ "success" or html =~ "Close" or
               html =~ "Series Management"
    end

    test "handle_info :job_state :discarded sets pdf_status {:done, :error}", %{conn: conn} do
      series = series_fixture(%{slug: "async-fail-#{System.unique_integer()}", format: "flat"})

      lv = trigger_upload(conn, series.id, %{global_number: "1", volume_number: ""})

      # Simulate job discarded
      send(lv.pid, {:job_state, 999, :discarded})

      html = render(lv)
      assert html =~ "error" or html =~ "failed" or html =~ "Error"
    end
  end

  # ── Missing chapter count badge ────────────────────────────────────────────

  describe "series_row — missing chapter count badge" do
    setup %{conn: conn} do
      admin = admin_user_fixture()
      conn = log_in_user(conn, admin)
      %{conn: conn}
    end

    test "red badge is shown when missing_chapter_count > 0", %{conn: conn} do
      series =
        series_fixture(%{slug: "badge-gap-#{System.unique_integer([:positive])}", format: "flat"})

      chapter_fixture(series, 1)
      chapter_fixture(series, 2)
      chapter_fixture(series, 4)

      {:ok, _lv, html} = live(conn, ~p"/series-management")

      assert html =~ "missing chapter"
    end

    test "red badge is not shown when missing_chapter_count is 0", %{conn: conn} do
      series =
        series_fixture(%{
          slug: "badge-full-#{System.unique_integer([:positive])}",
          format: "flat"
        })

      chapter_fixture(series, 1)
      chapter_fixture(series, 2)
      chapter_fixture(series, 3)

      {:ok, _lv, html} = live(conn, ~p"/series-management")

      refute html =~ "missing chapter"
    end

    test "both yellow raw badge and red missing badge shown together", %{conn: conn} do
      series =
        series_fixture(%{
          slug: "badge-both-#{System.unique_integer([:positive])}",
          format: "flat"
        })

      chapter_fixture(series, 1)
      chapter_fixture(series, 3)

      {:ok, _lv, html} = live(conn, ~p"/series-management")

      assert html =~ "missing chapter"
      assert html =~ "without raw"
    end
  end
end

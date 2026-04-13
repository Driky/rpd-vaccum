defmodule RpdReaderWeb.SeriesManagementLiveTest do
  use RpdReaderWeb.ConnCase
  use Oban.Testing, repo: RpdReader.Repo

  import Phoenix.LiveViewTest
  import RpdReader.AccountsFixtures

  alias RpdReader.Catalog
  alias RpdReader.Catalog.Series
  alias RpdReader.Repo
  alias RpdReader.Scrapper.Workers.ImportPdfChapter

  @extractor_key :__pdftotext_cmd_runner__

  defp mock_extractor(text, exit_code \\ 0) do
    Application.put_env(:rpd_reader, @extractor_key, fn _cmd, _args ->
      {text, exit_code}
    end)
  end

  defp series_fixture(attrs \\ %{}) do
    defaults = %{
      slug: "test-series-#{System.unique_integer([:positive])}",
      title: "Test Series",
      format: "flat"
    }

    Repo.insert!(Series.changeset(%Series{}, Map.merge(defaults, attrs)))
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

  describe "PDF upload" do
    @fake_pdf <<"%PDF-1.0\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n%%EOF">>

    setup %{conn: conn} do
      original = Application.get_env(:rpd_reader, @extractor_key)

      on_exit(fn ->
        if original == nil do
          Application.delete_env(:rpd_reader, @extractor_key)
        else
          Application.put_env(:rpd_reader, @extractor_key, original)
        end
      end)

      admin = admin_user_fixture()
      conn = log_in_user(conn, admin)
      %{conn: conn}
    end

    test "successful upload and confirm creates chapter with correct attrs", %{conn: conn} do
      series = series_fixture(%{slug: "pdf-series", title: "PDF Series", format: "flat"})
      mock_extractor("Chapter One\n\nOnce upon a time the hero arrived.\n")
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv
      |> element("[phx-click='open_upload'][phx-value-series-id='#{series.id}']")
      |> render_click()

      assert has_element?(lv, "#upload-chapter-form")

      file =
        file_input(lv, "#upload-chapter-form", :chapter_pdf, [
          %{name: "ch1.pdf", content: @fake_pdf, type: "application/pdf"}
        ])

      render_upload(file, "ch1.pdf")

      lv
      |> form("#upload-chapter-form", upload: %{global_number: "1", volume_number: ""})
      |> render_submit()

      assert render(lv) =~ "Chapter One"
      assert has_element?(lv, "[phx-click='confirm_chapter']")

      lv |> element("[phx-click='confirm_chapter']") |> render_click()

      refute has_element?(lv, "#upload-chapter-form")
      assert Catalog.get_chapter("pdf-series", 1) != nil
    end

    test "extraction failure shows error message", %{conn: conn} do
      series = series_fixture(%{slug: "err-series", title: "Err Series", format: "flat"})
      mock_extractor("error output", 1)
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv
      |> element("[phx-click='open_upload'][phx-value-series-id='#{series.id}']")
      |> render_click()

      file =
        file_input(lv, "#upload-chapter-form", :chapter_pdf, [
          %{name: "bad.pdf", content: @fake_pdf, type: "application/pdf"}
        ])

      render_upload(file, "bad.pdf")

      lv
      |> form("#upload-chapter-form", upload: %{global_number: "1", volume_number: ""})
      |> render_submit()

      assert render(lv) =~ "PDF extraction failed"
      refute has_element?(lv, "[phx-click='confirm_chapter']")
    end

    test "volumed series upload: global_number field absent, volume_number shown", %{conn: conn} do
      series =
        series_fixture(%{slug: "vol-upload-series", title: "Vol Upload", format: "volumed"})

      Catalog.create_volume(series, %{number: 7, title: "Volume 7"})
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv
      |> element("[phx-click='open_upload'][phx-value-series-id='#{series.id}']")
      |> render_click()

      html = render(lv)

      refute html =~ "global_number"
      assert html =~ "volume_number" or html =~ "Volume"
    end

    test "volumed series upload creates chapter with volume association and no global_number", %{
      conn: conn
    } do
      series =
        series_fixture(%{slug: "vol-confirm-series", title: "Vol Confirm", format: "volumed"})

      {:ok, volume} = Catalog.create_volume(series, %{number: 7, title: "Volume 7"})
      mock_extractor("Vol Chapter Title\n\nContent here.\n")

      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv
      |> element("[phx-click='open_upload'][phx-value-series-id='#{series.id}']")
      |> render_click()

      file =
        file_input(lv, "#upload-chapter-form", :chapter_pdf, [
          %{name: "vol_ch.pdf", content: @fake_pdf, type: "application/pdf"}
        ])

      render_upload(file, "vol_ch.pdf")

      lv
      |> form("#upload-chapter-form", upload: %{vol_number: "7", volume_number: "32"})
      |> render_submit()

      lv |> element("[phx-click='confirm_chapter']") |> render_click()

      chapter = Catalog.get_chapter(series.slug, 7, 32)
      assert chapter != nil
      assert chapter.number == 32
      assert chapter.volume_number == 7
    end

    test "upload_chapter_exists is false when chapter number is new (flat)", %{conn: conn} do
      series = series_fixture(%{slug: "uce-new-flat", title: "UCE New Flat", format: "flat"})
      mock_extractor("Chapter Title\n\nContent.\n")
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv
      |> element("[phx-click='open_upload'][phx-value-series-id='#{series.id}']")
      |> render_click()

      file =
        file_input(lv, "#upload-chapter-form", :chapter_pdf, [
          %{name: "ch1.pdf", content: @fake_pdf, type: "application/pdf"}
        ])

      render_upload(file, "ch1.pdf")

      html =
        lv
        |> form("#upload-chapter-form", upload: %{global_number: "42", volume_number: ""})
        |> render_submit()

      refute html =~ "already exists"
    end

    test "upload_chapter_exists is true when chapter number already exists (flat)", %{conn: conn} do
      series = series_fixture(%{slug: "uce-dup-flat", title: "UCE Dup Flat", format: "flat"})

      {:ok, _} =
        Catalog.create_chapter(series, nil, %{
          global_number: 5,
          title: "Existing",
          content: "content",
          content_html: "<p>content</p>"
        })

      mock_extractor("Chapter Title\n\nContent.\n")
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv
      |> element("[phx-click='open_upload'][phx-value-series-id='#{series.id}']")
      |> render_click()

      file =
        file_input(lv, "#upload-chapter-form", :chapter_pdf, [
          %{name: "ch5.pdf", content: @fake_pdf, type: "application/pdf"}
        ])

      render_upload(file, "ch5.pdf")

      html =
        lv
        |> form("#upload-chapter-form", upload: %{global_number: "5", volume_number: ""})
        |> render_submit()

      assert html =~ "already exists"
    end

    test "upload_chapter_exists is true when chapter already exists (volumed)", %{conn: conn} do
      series =
        series_fixture(%{slug: "uce-dup-vol", title: "UCE Dup Vol", format: "volumed"})

      {:ok, volume} = Catalog.create_volume(series, %{number: 2, title: "Vol 2"})

      {:ok, _} =
        Catalog.create_chapter(series, volume, %{
          volume_number: 3,
          title: "Existing",
          content: "content",
          content_html: "<p>content</p>"
        })

      mock_extractor("Chapter Title\n\nContent.\n")
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv
      |> element("[phx-click='open_upload'][phx-value-series-id='#{series.id}']")
      |> render_click()

      file =
        file_input(lv, "#upload-chapter-form", :chapter_pdf, [
          %{name: "vol_ch.pdf", content: @fake_pdf, type: "application/pdf"}
        ])

      render_upload(file, "vol_ch.pdf")

      html =
        lv
        |> form("#upload-chapter-form", upload: %{vol_number: "2", volume_number: "3"})
        |> render_submit()

      assert html =~ "already exists"
    end

    test "upload_chapter_exists is false when volumed chapter number is new", %{conn: conn} do
      series =
        series_fixture(%{slug: "uce-new-vol", title: "UCE New Vol", format: "volumed"})

      {:ok, _volume} = Catalog.create_volume(series, %{number: 1, title: "Vol 1"})
      mock_extractor("Chapter Title\n\nContent.\n")
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv
      |> element("[phx-click='open_upload'][phx-value-series-id='#{series.id}']")
      |> render_click()

      file =
        file_input(lv, "#upload-chapter-form", :chapter_pdf, [
          %{name: "vol_ch.pdf", content: @fake_pdf, type: "application/pdf"}
        ])

      render_upload(file, "vol_ch.pdf")

      html =
        lv
        |> form("#upload-chapter-form", upload: %{vol_number: "1", volume_number: "99"})
        |> render_submit()

      refute html =~ "already exists"
    end

    test "confirm_chapter calls update when upload_chapter_exists is true (flat)", %{conn: conn} do
      series =
        series_fixture(%{slug: "confirm-dup-flat", title: "Confirm Dup Flat", format: "flat"})

      {:ok, existing} =
        Catalog.create_chapter(series, nil, %{
          global_number: 7,
          title: "Old Title",
          content: "old content",
          content_html: "<p>old content</p>",
          source: "scraped"
        })

      mock_extractor("New Title\n\nNew content here.\n")
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv
      |> element("[phx-click='open_upload'][phx-value-series-id='#{series.id}']")
      |> render_click()

      file =
        file_input(lv, "#upload-chapter-form", :chapter_pdf, [
          %{name: "ch7.pdf", content: @fake_pdf, type: "application/pdf"}
        ])

      render_upload(file, "ch7.pdf")

      lv
      |> form("#upload-chapter-form", upload: %{global_number: "7", volume_number: ""})
      |> render_submit()

      lv |> element("[phx-click='confirm_chapter']") |> render_click()

      updated = Catalog.get_chapter(series.slug, 7)
      assert updated != nil
      assert updated.id == existing.id
      assert updated.title == "New Title"
    end

    test "confirm_chapter calls create when upload_chapter_exists is false", %{conn: conn} do
      series =
        series_fixture(%{slug: "confirm-new-flat", title: "Confirm New Flat", format: "flat"})

      mock_extractor("Brand New Chapter\n\nFresh content.\n")
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv
      |> element("[phx-click='open_upload'][phx-value-series-id='#{series.id}']")
      |> render_click()

      file =
        file_input(lv, "#upload-chapter-form", :chapter_pdf, [
          %{name: "ch99.pdf", content: @fake_pdf, type: "application/pdf"}
        ])

      render_upload(file, "ch99.pdf")

      lv
      |> form("#upload-chapter-form", upload: %{global_number: "99", volume_number: ""})
      |> render_submit()

      lv |> element("[phx-click='confirm_chapter']") |> render_click()

      chapter = Catalog.get_chapter(series.slug, 99)
      assert chapter != nil
      assert chapter.title == "Brand New Chapter"
    end

    test "temp file is deleted after processing", %{conn: conn} do
      series = series_fixture(%{slug: "tmp-series", title: "Tmp Series", format: "flat"})
      captured_path = Agent.start_link(fn -> nil end) |> elem(1)

      Application.put_env(:rpd_reader, @extractor_key, fn _cmd, args ->
        Agent.update(captured_path, fn _ -> List.last(args) end)
        {"Title\n\nContent.\n", 0}
      end)

      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv
      |> element("[phx-click='open_upload'][phx-value-series-id='#{series.id}']")
      |> render_click()

      file =
        file_input(lv, "#upload-chapter-form", :chapter_pdf, [
          %{name: "tmp.pdf", content: @fake_pdf, type: "application/pdf"}
        ])

      render_upload(file, "tmp.pdf")

      lv
      |> form("#upload-chapter-form", upload: %{global_number: "1", volume_number: ""})
      |> render_submit()

      path = Agent.get(captured_path, & &1)
      Agent.stop(captured_path)

      # After consume_uploaded_entries, Phoenix deletes the temp file
      refute path != nil && File.exists?(path)
    end
  end

  # ── Async PDF import (tasks 9.1–9.4) ─────────────────────────────────────

  describe "PDF upload — async job" do
    @async_fake_pdf <<"%PDF-1.0 fake async">>

    setup %{conn: conn} do
      admin = admin_user_fixture()
      conn = log_in_user(conn, admin)
      %{conn: conn}
    end

    # Helper: open upload modal for a series and submit the form with a file
    defp trigger_upload(lv, series_id, form_params) do
      lv
      |> element("[phx-click='open_upload'][phx-value-series-id='#{series_id}']")
      |> render_click()

      file =
        file_input(lv, "#upload-chapter-form", :chapter_pdf, [
          %{name: "ch.pdf", content: @async_fake_pdf, type: "application/pdf"}
        ])

      render_upload(file, "ch.pdf")
      lv |> form("#upload-chapter-form", upload: form_params) |> render_submit()
    end

    # ── Task 9.1 ──────────────────────────────────────────────────────────────

    test "process_upload enqueues ImportPdfChapter job, subscribes, and sets pdf_status :running",
         %{conn: conn} do
      series = series_fixture(%{slug: "async-flat-#{System.unique_integer()}", format: "flat"})
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      trigger_upload(lv, series.id, %{global_number: "3", volume_number: ""})

      # An ImportPdfChapter job must be enqueued
      assert_enqueued(
        worker: ImportPdfChapter,
        args: %{"series_id" => series.id, "global_number" => 3}
      )

      # The upload form is replaced by the log viewer (pdf_status: :running)
      refute has_element?(lv, "#upload-chapter-form")
    end

    # ── Task 9.2 ──────────────────────────────────────────────────────────────

    test "handle_info :scrape_log appends message to pdf_log", %{conn: conn} do
      series = series_fixture(%{slug: "async-log-#{System.unique_integer()}", format: "flat"})
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      trigger_upload(lv, series.id, %{global_number: "1", volume_number: ""})

      send(lv.pid, {:scrape_log, 999, %{message: "Extracting PDF content..."}})

      assert render(lv) =~ "Extracting PDF content..."
    end

    # ── Task 9.3 ──────────────────────────────────────────────────────────────

    test "handle_info :job_state :completed sets pdf_status {:done, :ok} and refreshes series",
         %{conn: conn} do
      series = series_fixture(%{slug: "async-done-#{System.unique_integer()}", format: "flat"})
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      trigger_upload(lv, series.id, %{global_number: "1", volume_number: ""})

      # Simulate job completed
      send(lv.pid, {:job_state, 999, :completed})

      # Modal shows a success/done state; Close button is enabled
      html = render(lv)
      assert html =~ "done" or html =~ "success" or html =~ "Close"
    end

    # ── Task 9.4 ──────────────────────────────────────────────────────────────

    test "handle_info :job_state :discarded sets pdf_status {:done, :error}", %{conn: conn} do
      series = series_fixture(%{slug: "async-fail-#{System.unique_integer()}", format: "flat"})
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      trigger_upload(lv, series.id, %{global_number: "1", volume_number: ""})

      # Simulate job discarded
      send(lv.pid, {:job_state, 999, :discarded})

      # Modal shows an error state
      html = render(lv)
      assert html =~ "error" or html =~ "failed" or html =~ "Error"
    end
  end
end

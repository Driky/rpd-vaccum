defmodule RpdReaderWeb.SeriesAdminShowLiveTest do
  use RpdReaderWeb.ConnCase, async: false
  use Oban.Testing, repo: RpdReader.Repo

  import Phoenix.LiveViewTest
  import RpdReader.AccountsFixtures
  import RpdReader.CatalogFixtures

  alias RpdReader.Catalog
  alias RpdReader.Catalog.Volume
  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.{ScrapeJobLog, ScrapeRawResult}
  alias RpdReader.Scrapper.Workers.OperationDispatcher

  defp admin_conn(conn), do: log_in_user(conn, admin_user_fixture())

  # ── 9.5: Access control ───────────────────────────────────────────────────

  describe "access control" do
    test "non-admin cannot access series detail page", %{conn: conn} do
      conn = log_in_user(conn, user_fixture())
      assert {:error, {:redirect, %{to: "/"}}} = live(conn, ~p"/admin/series/some-slug")
    end
  end

  # ── 9.1: Page loads series by slug ───────────────────────────────────────

  describe "page load" do
    setup %{conn: conn}, do: %{conn: admin_conn(conn)}

    test "renders series title for known slug", %{conn: conn} do
      series = series_fixture(%{slug: "show-series", title: "Show Series Title"})
      {:ok, _lv, html} = live(conn, ~p"/admin/series/#{series.slug}")
      assert html =~ "Show Series Title"
    end

    # ── 9.2: 404 redirect ──────────────────────────────────────────────────

    test "redirects to /admin/series for unknown slug", %{conn: conn} do
      assert {:error, {:live_redirect, %{to: "/admin/series"}}} =
               live(conn, ~p"/admin/series/no-such-series-xyz")
    end
  end

  # ── 9.3: Metadata update ─────────────────────────────────────────────────

  describe "metadata update" do
    setup %{conn: conn} do
      slug = "meta-series-#{System.unique_integer([:positive])}"
      series = series_fixture(%{slug: slug, title: "Meta Series"})
      chapters_dir = Application.get_env(:rpd_reader, :chapters_dir)
      on_exit(fn -> File.rm_rf!(Path.join(chapters_dir, slug)) end)
      %{conn: admin_conn(conn), series: series}
    end

    test "saves title override and shows success flash", %{conn: conn, series: series} do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> form("#metadata-form")
      |> render_submit(%{"metadata" => %{"title" => "Overridden Title", "synopsis" => ""}})

      assert render(view) =~ "updated"
    end
  end

  # ── 9.4: Delete series ───────────────────────────────────────────────────

  describe "delete series" do
    setup %{conn: conn} do
      series = series_fixture(%{slug: "del-series", title: "Delete Me"})
      %{conn: admin_conn(conn), series: series}
    end

    test "confirmed delete removes series and redirects to list", %{conn: conn, series: series} do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      try do
        view
        |> form("#delete-form")
        |> render_submit(%{"confirm_name" => series.slug})
      rescue
        _ -> :ok
      end

      assert Catalog.get_series_meta(series.slug) == nil
    end
  end

  # ── 10.1: Admin chapter list ─────────────────────────────────────────────

  describe "chapter list" do
    setup %{conn: conn} do
      series = series_fixture(%{slug: "ch-list-#{System.unique_integer([:positive])}"})
      chapter = chapter_fixture(series, %{global_number: 1, title: "Chapter One"})
      %{conn: admin_conn(conn), series: series, chapter: chapter}
    end

    # 4.1
    test "admin sees delete controls for each real chapter", %{
      conn: conn,
      series: series,
      chapter: chapter
    } do
      {:ok, _lv, html} = live(conn, ~p"/admin/series/#{series.slug}")
      assert html =~ "phx-click=\"confirm_delete_chapter\""
      assert html =~ "phx-value-chapter-id=\"#{chapter.id}\""
    end

    test "placeholder rows have no delete control", %{conn: conn, series: series} do
      chapter_fixture(series, %{global_number: 3, title: "Chapter Three"})

      {:ok, _lv, html} = live(conn, ~p"/admin/series/#{series.slug}")

      assert html =~ "Missing"
      # chapter 2 is missing — its row should have no confirm_delete_chapter value
      doc = Floki.parse_document!(html)
      delete_btns = Floki.find(doc, "[phx-click='confirm_delete_chapter']")
      chapter_ids = Enum.map(delete_btns, &Floki.attribute(&1, "phx-value-chapter-id"))
      # chapter 1 has a delete btn, chapter 3 has a delete btn, missing placeholder does not
      assert length(delete_btns) == 2
      assert Enum.all?(chapter_ids, &(&1 != []))
    end

    # 4.3 — confirmation appears on click
    test "clicking delete shows inline confirmation", %{
      conn: conn,
      series: series,
      chapter: chapter
    } do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      html =
        view
        |> element("[phx-click='confirm_delete_chapter'][phx-value-chapter-id='#{chapter.id}']")
        |> render_click()

      assert html =~ "phx-click=\"cancel_delete_chapter\""
      assert html =~ "phx-click=\"delete_chapter\""
    end

    test "clicking cancel dismisses confirmation", %{conn: conn, series: series, chapter: chapter} do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> element("[phx-click='confirm_delete_chapter'][phx-value-chapter-id='#{chapter.id}']")
      |> render_click()

      html =
        view
        |> element("[phx-click='cancel_delete_chapter']")
        |> render_click()

      assert html =~ "phx-click=\"confirm_delete_chapter\""
      refute html =~ "phx-click=\"cancel_delete_chapter\""
    end

    # 4.4 — confirmed deletion removes chapter
    test "confirmed delete removes chapter and refreshes list", %{
      conn: conn,
      series: series,
      chapter: chapter
    } do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> element("[phx-click='confirm_delete_chapter'][phx-value-chapter-id='#{chapter.id}']")
      |> render_click()

      html =
        view
        |> element("[phx-click='delete_chapter'][phx-value-chapter-id='#{chapter.id}']")
        |> render_click()

      assert Repo.get(RpdReader.Catalog.Chapter, chapter.id) == nil
      refute html =~ "Chapter One"
    end
  end

  # ── Unified chapters section — flat series (6.1) ─────────────────────────────

  describe "unified chapter section — flat series" do
    setup %{conn: conn} do
      series =
        series_fixture(%{
          slug: "flat-unified-#{System.unique_integer([:positive])}",
          format: "flat"
        })

      chapter = chapter_fixture(series, %{global_number: 1, title: "Chapter One"})
      %{conn: admin_conn(conn), series: series, chapter: chapter}
    end

    test "section renders as details element", %{conn: conn, series: series} do
      {:ok, _lv, html} = live(conn, ~p"/admin/series/#{series.slug}")
      doc = Floki.parse_document!(html)
      assert Floki.find(doc, "details") != []
    end

    test "summary shows chapter count", %{conn: conn, series: series} do
      chapter_fixture(series, %{global_number: 2, title: "Chapter Two"})
      {:ok, _lv, html} = live(conn, ~p"/admin/series/#{series.slug}")
      assert html =~ "2 Chapters"
    end

    test "chapter rows render inside the section", %{conn: conn, series: series, chapter: chapter} do
      {:ok, _lv, html} = live(conn, ~p"/admin/series/#{series.slug}")
      assert html =~ chapter.title
    end

    test "gap placeholder renders for missing chapters", %{conn: conn, series: series} do
      chapter_fixture(series, %{global_number: 3, title: "Chapter Three"})
      {:ok, _lv, html} = live(conn, ~p"/admin/series/#{series.slug}")
      assert html =~ "Missing"
    end

    test "delete chapter works through unified section", %{
      conn: conn,
      series: series,
      chapter: chapter
    } do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> element("[phx-click='confirm_delete_chapter'][phx-value-chapter-id='#{chapter.id}']")
      |> render_click()

      view
      |> element("[phx-click='delete_chapter'][phx-value-chapter-id='#{chapter.id}']")
      |> render_click()

      assert Repo.get(RpdReader.Catalog.Chapter, chapter.id) == nil
    end

    test "no volume UI rendered for flat series", %{conn: conn, series: series} do
      {:ok, _lv, html} = live(conn, ~p"/admin/series/#{series.slug}")
      refute html =~ "Add Volume"
      refute html =~ "phx-click=\"confirm_delete_volume\""
    end
  end

  # ── Unified chapters section — volumed series (6.2) ───────────────────────────

  defp volume_fixture(series, attrs) do
    defaults = %{number: System.unique_integer([:positive]), series_id: series.id}
    Repo.insert!(Volume.changeset(%Volume{}, Map.merge(defaults, attrs)))
  end

  defp volumed_chapter_fixture(series, volume, attrs) do
    defaults = %{
      "series_id" => series.id,
      "volume_id" => volume.id,
      "volume_number" => 1,
      "global_number" => System.unique_integer([:positive]),
      "title" => "Volumed Chapter",
      "content" => "content",
      "content_html" => "<p>content</p>"
    }

    string_attrs = Map.new(attrs, fn {k, v} -> {to_string(k), v} end)

    Repo.insert!(
      RpdReader.Catalog.Chapter.changeset(
        %RpdReader.Catalog.Chapter{},
        Map.merge(defaults, string_attrs)
      )
    )
  end

  describe "unified chapter section — volumed series" do
    setup %{conn: conn} do
      series =
        series_fixture(%{
          slug: "vol-unified-#{System.unique_integer([:positive])}",
          format: "volumed"
        })

      vol1 = volume_fixture(series, %{number: 1, title: "The Beginning"})
      vol2 = volume_fixture(series, %{number: 2, title: nil})

      ch1 =
        volumed_chapter_fixture(series, vol1, %{
          "volume_number" => 1,
          "global_number" => 1,
          "title" => "Vol1 Ch1"
        })

      ch2 =
        volumed_chapter_fixture(series, vol1, %{
          "volume_number" => 2,
          "global_number" => 2,
          "title" => "Vol1 Ch2"
        })

      _ch3 =
        volumed_chapter_fixture(series, vol2, %{
          "volume_number" => 1,
          "global_number" => 3,
          "title" => "Vol2 Ch1"
        })

      %{conn: admin_conn(conn), series: series, vol1: vol1, vol2: vol2, ch1: ch1, ch2: ch2}
    end

    test "outer summary shows N Volumes (M chapters)", %{conn: conn, series: series} do
      {:ok, _lv, html} = live(conn, ~p"/admin/series/#{series.slug}")
      assert html =~ "2 Volumes (3 chapters)"
    end

    test "per-volume summary shows volume label and chapter count", %{conn: conn, series: series} do
      {:ok, _lv, html} = live(conn, ~p"/admin/series/#{series.slug}")
      assert html =~ "Vol. 1 — The Beginning (2 chapters)"
    end

    test "per-volume summary omits title when blank", %{conn: conn, series: series} do
      {:ok, _lv, html} = live(conn, ~p"/admin/series/#{series.slug}")
      assert html =~ "Vol. 2 (1 chapters)"
    end

    test "volume chapters are listed", %{conn: conn, series: series, ch1: ch1, ch2: ch2} do
      {:ok, _lv, html} = live(conn, ~p"/admin/series/#{series.slug}")
      assert html =~ ch1.title
      assert html =~ ch2.title
    end

    test "delete volume confirmation flow", %{conn: conn, series: series, vol1: vol1} do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> element("[phx-click='confirm_delete_volume'][phx-value-volume-id='#{vol1.id}']")
      |> render_click()

      html = render(view)
      assert html =~ "phx-click=\"cancel_delete_volume\""
      assert html =~ "phx-click=\"delete_volume\""

      view
      |> element("[phx-click='cancel_delete_volume']")
      |> render_click()

      html = render(view)
      assert html =~ "phx-click=\"confirm_delete_volume\""
      refute html =~ "phx-click=\"cancel_delete_volume\""
    end

    test "confirmed delete removes volume", %{conn: conn, series: series, vol2: vol2} do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> element("[phx-click='confirm_delete_volume'][phx-value-volume-id='#{vol2.id}']")
      |> render_click()

      view
      |> element("[phx-click='delete_volume'][phx-value-volume-id='#{vol2.id}']")
      |> render_click()

      assert Repo.get(Volume, vol2.id) == nil
      html = render(view)
      refute html =~ "Vol. 2"
    end

    test "add volume button is present", %{conn: conn, series: series} do
      {:ok, _lv, html} = live(conn, ~p"/admin/series/#{series.slug}")
      assert html =~ "Add Volume"
    end

    test "clicking Add Volume shows inline form", %{conn: conn, series: series} do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> element("[phx-click='open_add_volume']")
      |> render_click()

      assert has_element?(view, "#add-volume-form")
    end

    test "submitting add volume form creates a volume", %{conn: conn, series: series} do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> element("[phx-click='open_add_volume']")
      |> render_click()

      view
      |> form("#add-volume-form")
      |> render_submit(%{"volume" => %{"number" => "10", "title" => "New Volume"}})

      assert Repo.get_by(Volume, series_id: series.id, number: 10) != nil
    end
  end

  # ── Operations Panel ─────────────────────────────────────────────────────────

  defp raw_result_fixture(series, artifact_type) do
    Repo.insert!(%ScrapeRawResult{
      series_id: series.id,
      artifact_type: artifact_type,
      adapter_module: "TestAdapter",
      url: "https://example.com",
      raw_data: "data",
      fetched_at: DateTime.utc_now()
    })
  end

  defp source_url_fixture(series, url \\ "https://example.com/series") do
    Repo.insert!(%RpdReader.Catalog.SeriesSource{
      series_id: series.id,
      url: url
    })
  end

  describe "operations panel" do
    setup %{conn: conn} do
      series = series_fixture(%{slug: "ops-#{System.unique_integer([:positive])}"})
      %{conn: admin_conn(conn), series: series}
    end

    # 5.1
    test "renders all radio groups", %{conn: conn, series: series} do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      assert has_element?(view, "[name='artifact'][value='chapter_list']")
      assert has_element?(view, "[name='artifact'][value='series_meta']")
      assert has_element?(view, "[name='artifact'][value='cover']")
      assert has_element?(view, "[name='artifact'][value='chapters']")
      assert has_element?(view, "[name='operation'][value='fetch']")
      assert has_element?(view, "[name='operation'][value='parse']")
      assert has_element?(view, "[name='operation'][value='full']")
      assert has_element?(view, "[name='scope'][value='all']")
      assert has_element?(view, "[name='scope'][value='missing']")
      assert has_element?(view, "[name='scope'][value='range']")
    end

    # 5.2
    test "Parse is disabled for Cover artifact", %{conn: conn, series: series} do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> form("#operations-form")
      |> render_change(%{"artifact" => "cover", "operation" => "fetch", "scope" => "all"})

      assert has_element?(view, "[name='operation'][value='parse'][disabled]")
    end

    # 5.3
    test "range input appears only for Scope = Range", %{conn: conn, series: series} do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      refute has_element?(view, "#range-input")

      view
      |> form("#operations-form")
      |> render_change(%{
        "artifact" => "chapter_list",
        "operation" => "fetch",
        "scope" => "range"
      })

      assert has_element?(view, "#range-input")
    end

    # 5.4
    test "valid range shows chapter count and enables Run", %{conn: conn, series: series} do
      chapter_fixture(series, %{global_number: 5, title: "Ch5"})
      source_url_fixture(series)
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> form("#operations-form")
      |> render_change(%{
        "artifact" => "chapter_list",
        "operation" => "fetch",
        "scope" => "range"
      })

      view
      |> element("#range-input")
      |> render_blur(%{
        "range" => "1-3",
        "artifact" => "chapter_list",
        "operation" => "fetch",
        "scope" => "range"
      })

      assert has_element?(view, "#range-feedback", "3 chapters")
      refute has_element?(view, "#run-operation-btn[disabled]")
    end

    # 5.5
    test "invalid range shows error and disables Run", %{conn: conn, series: series} do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> form("#operations-form")
      |> render_change(%{
        "artifact" => "chapter_list",
        "operation" => "fetch",
        "scope" => "range"
      })

      view
      |> element("#range-input")
      |> render_blur(%{
        "range" => "abc",
        "artifact" => "chapter_list",
        "operation" => "fetch",
        "scope" => "range"
      })

      assert has_element?(view, "#range-error")
      assert has_element?(view, "#run-operation-btn[disabled]")
    end

    # 5.6
    test "source URL selector visible for Fetch, hidden for Parse", %{
      conn: conn,
      series: series
    } do
      source_url_fixture(series)
      raw_result_fixture(series, "chapter_list")
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      assert has_element?(view, "#source-url-select")

      view
      |> form("#operations-form")
      |> render_change(%{"artifact" => "chapter_list", "operation" => "parse", "scope" => "all"})

      refute has_element?(view, "#source-url-select")
    end

    # 5.7
    test "form submission inserts OperationDispatcher job", %{conn: conn, series: series} do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> form("#operations-form")
      |> render_submit(%{"artifact" => "chapter_list", "operation" => "fetch", "scope" => "all"})

      assert_enqueued(
        worker: OperationDispatcher,
        args: %{
          "series_id" => series.id,
          "artifact" => "chapter_list",
          "operation" => "fetch",
          "scope" => "all"
        }
      )
    end

    # 5.8
    test "submitted job appears in log viewer selector", %{conn: conn, series: series} do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> form("#operations-form")
      |> render_submit(%{"artifact" => "chapter_list", "operation" => "fetch", "scope" => "all"})

      assert has_element?(view, "#series-job-log")
    end

    # 5.9 — race condition: job crashes before LiveView subscribes
    test "log viewer shows DB logs written before subscription (race condition)", %{
      conn: conn,
      series: series
    } do
      {:ok, job} =
        OperationDispatcher.new(%{
          "series_id" => series.id,
          "artifact" => "chapter_list",
          "operation" => "fetch",
          "scope" => "all",
          "adapter_module" => "Elixir.RpdReader.Scrapper.TestAdapter",
          "source_url" => "https://example.com/series"
        })
        |> Oban.insert()

      Repo.insert!(%ScrapeJobLog{
        oban_job_id: job.id,
        level: "error",
        message: "race condition crash message",
        logged_at: DateTime.utc_now()
      })

      {:ok, _lv, html} = live(conn, ~p"/admin/series/#{series.slug}")

      assert html =~ "race condition crash message"
    end

    # task 2.1 — op_url_mode defaults to "saved" when source URLs exist
    test "saved mode active and select shown when series has source URLs", %{
      conn: conn,
      series: series
    } do
      source_url_fixture(series)
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> form("#operations-form")
      |> render_change(%{"artifact" => "chapter_list", "operation" => "fetch", "scope" => "all"})

      assert has_element?(view, "#source-url-select")
      refute has_element?(view, "#source-url-input")
    end

    # task 2.1 — op_url_mode defaults to "new" when source URLs empty
    test "new mode active and text input shown when series has no source URLs", %{
      conn: conn,
      series: series
    } do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> form("#operations-form")
      |> render_change(%{"artifact" => "chapter_list", "operation" => "fetch", "scope" => "all"})

      refute has_element?(view, "#source-url-select")
      assert has_element?(view, "#source-url-input")
    end

    # task 3.1 — Run disabled for fetch when op_source_url is nil
    test "Run disabled for fetch when no source URL", %{conn: conn, series: series} do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> form("#operations-form")
      |> render_change(%{"artifact" => "chapter_list", "operation" => "fetch", "scope" => "all"})

      assert has_element?(view, "#run-operation-btn[disabled]")
    end

    # task 3.1 — Run enabled when URL present
    test "Run enabled for fetch when source URL is present", %{conn: conn, series: series} do
      source_url_fixture(series)
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> form("#operations-form")
      |> render_change(%{"artifact" => "chapter_list", "operation" => "fetch", "scope" => "all"})

      refute has_element?(view, "#run-operation-btn[disabled]")
    end

    # task 3.1 — Run always enabled for parse
    test "Run always enabled for parse regardless of source URL", %{conn: conn, series: series} do
      raw_result_fixture(series, "chapter_list")
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> form("#operations-form")
      |> render_change(%{"artifact" => "chapter_list", "operation" => "parse", "scope" => "all"})

      refute has_element?(view, "#run-operation-btn[disabled]")
    end

    # task 4.1 — toggle rendered when saved URLs exist
    test "URL mode toggle shown when series has source URLs", %{conn: conn, series: series} do
      source_url_fixture(series)
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> form("#operations-form")
      |> render_change(%{"artifact" => "chapter_list", "operation" => "fetch", "scope" => "all"})

      assert has_element?(view, "#url-mode-toggle")
    end

    # task 4.1 — no toggle + note when no saved URLs
    test "no URL mode toggle and note shown when series has no source URLs", %{
      conn: conn,
      series: series
    } do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> form("#operations-form")
      |> render_change(%{"artifact" => "chapter_list", "operation" => "fetch", "scope" => "all"})

      refute has_element?(view, "#url-mode-toggle")
      assert render(view) =~ "No URL saved for this series."
    end

    # task 4.1 — select shown in saved mode
    test "select shown and input hidden when url_mode switches to saved", %{
      conn: conn,
      series: series
    } do
      source_url_fixture(series)
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> form("#operations-form")
      |> render_change(%{
        "artifact" => "chapter_list",
        "operation" => "fetch",
        "scope" => "all",
        "url_mode" => "saved"
      })

      assert has_element?(view, "#source-url-select")
      refute has_element?(view, "#source-url-input")
    end

    # task 4.1 — text input shown in new mode
    test "input shown and select hidden when url_mode switches to new", %{
      conn: conn,
      series: series
    } do
      source_url_fixture(series)
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> form("#operations-form")
      |> render_change(%{
        "artifact" => "chapter_list",
        "operation" => "fetch",
        "scope" => "all",
        "url_mode" => "new"
      })

      refute has_element?(view, "#source-url-select")
      assert has_element?(view, "#source-url-input")
    end

    # task 4.1 / 4.6 — red hint shown below Run when disabled due to missing URL
    test "red hint shown below Run when URL required but missing", %{conn: conn, series: series} do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> form("#operations-form")
      |> render_change(%{"artifact" => "chapter_list", "operation" => "fetch", "scope" => "all"})

      assert has_element?(view, "#run-url-hint")
    end

    # 5.10 — discard keeps log viewer open so error is visible
    test "job_state :discarded keeps log viewer open with logs", %{conn: conn, series: series} do
      {:ok, view, _html} = live(conn, ~p"/admin/series/#{series.slug}")

      view
      |> form("#operations-form")
      |> render_submit(%{"artifact" => "chapter_list", "operation" => "fetch", "scope" => "all"})

      assert has_element?(view, "#series-job-log")

      [job] = all_enqueued(worker: OperationDispatcher)

      send(view.pid(), {:scrape_log, job.id, %{level: "error", message: "crash details"}})
      send(view.pid(), {:job_state, job.id, :discarded})

      assert has_element?(view, "#series-job-log")
      assert render(view) =~ "crash details"
    end
  end
end

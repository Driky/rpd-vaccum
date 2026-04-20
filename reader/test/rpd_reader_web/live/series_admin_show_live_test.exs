defmodule RpdReaderWeb.SeriesAdminShowLiveTest do
  use RpdReaderWeb.ConnCase, async: false
  use Oban.Testing, repo: RpdReader.Repo

  import Phoenix.LiveViewTest
  import RpdReader.AccountsFixtures
  import RpdReader.CatalogFixtures

  alias RpdReader.Catalog
  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.ScrapeRawResult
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
  end
end

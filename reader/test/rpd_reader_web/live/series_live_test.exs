defmodule RpdReaderWeb.SeriesLiveTest do
  use RpdReaderWeb.ConnCase

  import Phoenix.LiveViewTest
  import RpdReader.AccountsFixtures

  alias RpdReader.Catalog.{Chapter, Series, Volume}
  alias RpdReader.Reading
  alias RpdReader.Repo

  # ── Fixtures ──────────────────────────────────────────────────────────────

  defp flat_series_fixture(slug) do
    Repo.insert!(Series.changeset(%Series{}, %{slug: slug, title: "Flat Series", format: "flat"}))
  end

  defp volumed_series_fixture(slug) do
    Repo.insert!(
      Series.changeset(%Series{}, %{slug: slug, title: "Volumed Series", format: "volumed"})
    )
  end

  defp volume_fixture(series, number) do
    Repo.insert!(
      Volume.changeset(%Volume{}, %{series_id: series.id, number: number, title: "Vol #{number}"})
    )
  end

  defp flat_chapter_fixture(series, global_number) do
    Repo.insert!(
      Chapter.changeset(%Chapter{}, %{
        series_id: series.id,
        global_number: global_number,
        title: "Chapter #{global_number}",
        content: "content",
        content_html: "<p>content #{global_number}</p>"
      })
    )
  end

  defp volumed_chapter_fixture(series, volume, volume_number) do
    Repo.insert!(
      Chapter.changeset(%Chapter{}, %{
        series_id: series.id,
        volume_id: volume.id,
        volume_number: volume_number,
        title: "Vol #{volume.number} Ch #{volume_number}",
        content: "content",
        content_html: "<p>content</p>"
      })
    )
  end

  # ── Flat series ────────────────────────────────────────────────────────────

  describe "SeriesLive :show — flat series" do
    setup %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      series = flat_series_fixture("flat-sv-#{System.unique_integer([:positive])}")
      %{conn: conn, user: user, series: series}
    end

    test "chapter list links use flat URL /serie/:slug/:number", %{conn: conn, series: series} do
      flat_chapter_fixture(series, 3)

      {:ok, _lv, html} = live(conn, ~p"/serie/#{series.slug}")

      assert html =~ ~r|/serie/#{series.slug}/3|
    end

    test "read status is checked by chapter.id (MapSet of ids)", %{
      conn: conn,
      user: user,
      series: series
    } do
      chapter = flat_chapter_fixture(series, 1)
      _ch2 = flat_chapter_fixture(series, 2)

      Reading.mark_read(user.id, chapter.id)

      {:ok, _lv, html} = live(conn, ~p"/serie/#{series.slug}")

      # The read chapter's toggle button should have the accent background (read state)
      assert html =~ "background-color: var(--reader-accent)"
    end

    test "toggle_read marks chapter as read using chapter_id", %{
      conn: conn,
      user: user,
      series: series
    } do
      chapter = flat_chapter_fixture(series, 5)

      {:ok, lv, _html} = live(conn, ~p"/serie/#{series.slug}")

      refute Reading.list_read_chapter_ids(user.id, series.id) |> MapSet.member?(chapter.id)

      lv
      |> element("[phx-click='toggle_read'][phx-value-chapter-id='#{chapter.id}']")
      |> render_click()

      assert Reading.list_read_chapter_ids(user.id, series.id) |> MapSet.member?(chapter.id)
    end

    test "toggle_read marks chapter as unread using chapter_id", %{
      conn: conn,
      user: user,
      series: series
    } do
      chapter = flat_chapter_fixture(series, 6)
      Reading.mark_read(user.id, chapter.id)

      {:ok, lv, _html} = live(conn, ~p"/serie/#{series.slug}")

      assert Reading.list_read_chapter_ids(user.id, series.id) |> MapSet.member?(chapter.id)

      lv
      |> element("[phx-click='toggle_read'][phx-value-chapter-id='#{chapter.id}']")
      |> render_click()

      refute Reading.list_read_chapter_ids(user.id, series.id) |> MapSet.member?(chapter.id)
    end
  end

  # ── Volumed series ─────────────────────────────────────────────────────────

  describe "SeriesLive :show — volumed series" do
    setup %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      series = volumed_series_fixture("vol-sv-#{System.unique_integer([:positive])}")
      %{conn: conn, user: user, series: series}
    end

    test "chapter list links use volumed URL /serie/:slug/volume/:vol/chapter/:ch", %{
      conn: conn,
      series: series
    } do
      volume = volume_fixture(series, 7)
      volumed_chapter_fixture(series, volume, 32)

      {:ok, _lv, html} = live(conn, ~p"/serie/#{series.slug}")

      assert html =~ ~r|/serie/#{series.slug}/volume/7/chapter/32|
    end

    test "read status is checked by chapter.id for volumed chapters", %{
      conn: conn,
      user: user,
      series: series
    } do
      volume = volume_fixture(series, 1)
      chapter = volumed_chapter_fixture(series, volume, 1)
      _ch2 = volumed_chapter_fixture(series, volume, 2)

      Reading.mark_read(user.id, chapter.id)

      {:ok, _lv, html} = live(conn, ~p"/serie/#{series.slug}")

      assert html =~ "background-color: var(--reader-accent)"
    end

    test "toggle_read marks volumed chapter as read using chapter_id", %{
      conn: conn,
      user: user,
      series: series
    } do
      volume = volume_fixture(series, 2)
      chapter = volumed_chapter_fixture(series, volume, 3)

      {:ok, lv, _html} = live(conn, ~p"/serie/#{series.slug}")

      refute Reading.list_read_chapter_ids(user.id, series.id) |> MapSet.member?(chapter.id)

      lv
      |> element("[phx-click='toggle_read'][phx-value-chapter-id='#{chapter.id}']")
      |> render_click()

      assert Reading.list_read_chapter_ids(user.id, series.id) |> MapSet.member?(chapter.id)
    end
  end

  # ── Delete controls (task 4.2) ────────────────────────────────────────────

  describe "SeriesLive :show — no delete controls" do
    test "admin user sees no delete controls on reader page", %{conn: conn} do
      admin = admin_user_fixture()
      conn = log_in_user(conn, admin)

      series = flat_series_fixture("admin-no-del-#{System.unique_integer([:positive])}")
      flat_chapter_fixture(series, 1)

      {:ok, _lv, html} = live(conn, ~p"/serie/#{series.slug}")

      refute html =~ "confirm_delete_chapter"
      refute html =~ "delete_chapter"
    end

    test "regular user sees no delete controls on reader page", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)

      series = flat_series_fixture("user-no-del-#{System.unique_integer([:positive])}")
      flat_chapter_fixture(series, 1)

      {:ok, _lv, html} = live(conn, ~p"/serie/#{series.slug}")

      refute html =~ "confirm_delete_chapter"
      refute html =~ "delete_chapter"
    end
  end

  # ── Missing chapter placeholders (task 4.5) ────────────────────────────────

  describe "SeriesLive :show — missing chapter placeholders" do
    setup %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      series = flat_series_fixture("placeholder-#{System.unique_integer([:positive])}")
      %{conn: conn, user: user, series: series}
    end

    test "placeholder row is rendered at gap position", %{conn: conn, series: series} do
      flat_chapter_fixture(series, 1)
      flat_chapter_fixture(series, 2)
      flat_chapter_fixture(series, 4)

      {:ok, _lv, html} = live(conn, ~p"/serie/#{series.slug}")

      assert html =~ "Missing"
    end

    test "placeholder row has no navigation link", %{conn: conn, series: series} do
      flat_chapter_fixture(series, 1)
      flat_chapter_fixture(series, 3)

      {:ok, _lv, html} = live(conn, ~p"/serie/#{series.slug}")

      assert html =~ "Missing"
      refute html =~ ~r|href="[^"]*#{series.slug}/2"|
    end

    test "real chapters before and after gap remain navigable", %{conn: conn, series: series} do
      flat_chapter_fixture(series, 1)
      flat_chapter_fixture(series, 3)

      {:ok, _lv, html} = live(conn, ~p"/serie/#{series.slug}")

      assert html =~ ~r|href="[^"]*#{series.slug}/1"|
      assert html =~ ~r|href="[^"]*#{series.slug}/3"|
    end

    test "placeholder has no read toggle button", %{conn: conn, series: series} do
      flat_chapter_fixture(series, 1)
      flat_chapter_fixture(series, 3)

      {:ok, lv, _html} = live(conn, ~p"/serie/#{series.slug}")

      assert has_element?(lv, "[phx-click='toggle_read']")

      toggle_buttons =
        lv |> render() |> Floki.parse_document!() |> Floki.find("[phx-click='toggle_read']")

      assert length(toggle_buttons) == 2
    end

    test "placeholder is visible to non-admin users", %{conn: conn, series: series} do
      flat_chapter_fixture(series, 1)
      flat_chapter_fixture(series, 3)

      {:ok, _lv, html} = live(conn, ~p"/serie/#{series.slug}")

      assert html =~ "Missing"
    end
  end
end

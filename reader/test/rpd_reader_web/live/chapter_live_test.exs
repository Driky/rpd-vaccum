defmodule RpdReaderWeb.ChapterLiveTest do
  use RpdReaderWeb.ConnCase

  import Phoenix.LiveViewTest
  import RpdReader.AccountsFixtures

  alias RpdReader.Catalog.{Chapter, Series, Volume}
  alias RpdReader.Reading
  alias RpdReader.Repo

  # ── Fixtures ──────────────────────────────────────────────────────────────

  defp flat_series_fixture(slug) do
    Repo.insert!(
      Series.changeset(%Series{}, %{slug: slug, title: "Flat Series", format: "flat"})
    )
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
        content_html: "<p>content vol #{volume.number} ch #{volume_number}</p>"
      })
    )
  end

  # ── Flat series ────────────────────────────────────────────────────────────

  describe "flat series /serie/:slug/:chapter" do
    setup %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      series = flat_series_fixture("flat-ch-#{System.unique_integer([:positive])}")
      %{conn: conn, user: user, series: series}
    end

    test "loads chapter by global_number", %{conn: conn, series: series} do
      flat_chapter_fixture(series, 3)

      {:ok, _lv, html} = live(conn, ~p"/serie/#{series.slug}/3")

      assert html =~ "Chapter 3"
    end

    test "shows 'not available' when chapter does not exist", %{conn: conn, series: series} do
      {:ok, _lv, html} = live(conn, ~p"/serie/#{series.slug}/99")

      assert html =~ "not available"
    end

    test "is_read uses chapter.id via list_read_chapter_ids/2", %{
      conn: conn,
      user: user,
      series: series
    } do
      chapter = flat_chapter_fixture(series, 1)
      Reading.mark_read(user.id, chapter.id)

      {:ok, _lv, html} = live(conn, ~p"/serie/#{series.slug}/1")

      assert html =~ "✓"
    end

    test "chapter_read event marks chapter as read using chapter.id", %{
      conn: conn,
      user: user,
      series: series
    } do
      chapter = flat_chapter_fixture(series, 2)

      {:ok, lv, _html} = live(conn, ~p"/serie/#{series.slug}/2")

      refute Reading.list_read_chapter_ids(user.id, series.id) |> MapSet.member?(chapter.id)

      lv |> render_hook("chapter_read", %{})

      assert Reading.list_read_chapter_ids(user.id, series.id) |> MapSet.member?(chapter.id)
    end

    test "navigate_next patch to next flat chapter", %{conn: conn, series: series} do
      flat_chapter_fixture(series, 1)
      ch2 = flat_chapter_fixture(series, 2)

      {:ok, lv, _html} = live(conn, ~p"/serie/#{series.slug}/1")

      html = lv |> element("button[phx-click='navigate_next']") |> render_click()

      assert html =~ ch2.title
    end

    test "navigate_prev patch to prev flat chapter", %{conn: conn, series: series} do
      ch1 = flat_chapter_fixture(series, 1)
      flat_chapter_fixture(series, 2)

      {:ok, lv, _html} = live(conn, ~p"/serie/#{series.slug}/2")

      html = lv |> element("button[phx-click='navigate_prev']") |> render_click()

      assert html =~ ch1.title
    end
  end

  # ── Volumed series ─────────────────────────────────────────────────────────

  describe "volumed series /serie/:slug/volume/:vol/chapter/:ch" do
    setup %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)
      series = volumed_series_fixture("vol-ch-#{System.unique_integer([:positive])}")
      %{conn: conn, user: user, series: series}
    end

    test "loads chapter by volume_number and chapter_within_volume", %{
      conn: conn,
      series: series
    } do
      volume = volume_fixture(series, 7)
      volumed_chapter_fixture(series, volume, 32)

      {:ok, _lv, html} = live(conn, ~p"/serie/#{series.slug}/volume/7/chapter/32")

      assert html =~ "Vol 7 Ch 32"
    end

    test "shows 'not available' when chapter does not exist", %{conn: conn, series: series} do
      _volume = volume_fixture(series, 1)

      {:ok, _lv, html} = live(conn, ~p"/serie/#{series.slug}/volume/1/chapter/99")

      assert html =~ "not available"
    end

    test "is_read uses chapter.id via list_read_chapter_ids/2", %{
      conn: conn,
      user: user,
      series: series
    } do
      volume = volume_fixture(series, 1)
      chapter = volumed_chapter_fixture(series, volume, 1)
      Reading.mark_read(user.id, chapter.id)

      {:ok, _lv, html} = live(conn, ~p"/serie/#{series.slug}/volume/1/chapter/1")

      assert html =~ "✓"
    end

    test "chapter_read event marks chapter as read using chapter.id", %{
      conn: conn,
      user: user,
      series: series
    } do
      volume = volume_fixture(series, 2)
      chapter = volumed_chapter_fixture(series, volume, 5)

      {:ok, lv, _html} = live(conn, ~p"/serie/#{series.slug}/volume/2/chapter/5")

      refute Reading.list_read_chapter_ids(user.id, series.id) |> MapSet.member?(chapter.id)

      lv |> render_hook("chapter_read", %{})

      assert Reading.list_read_chapter_ids(user.id, series.id) |> MapSet.member?(chapter.id)
    end

    test "navigate_next crosses volume boundary using get_next_chapter/2", %{
      conn: conn,
      series: series
    } do
      vol1 = volume_fixture(series, 1)
      vol2 = volume_fixture(series, 2)
      volumed_chapter_fixture(series, vol1, 1)
      ch2 = volumed_chapter_fixture(series, vol2, 1)

      {:ok, lv, _html} = live(conn, ~p"/serie/#{series.slug}/volume/1/chapter/1")

      html = lv |> element("button[phx-click='navigate_next']") |> render_click()

      assert html =~ ch2.title
    end

    test "navigate_prev crosses volume boundary using get_prev_chapter/2", %{
      conn: conn,
      series: series
    } do
      vol1 = volume_fixture(series, 1)
      vol2 = volume_fixture(series, 2)
      ch1 = volumed_chapter_fixture(series, vol1, 5)
      volumed_chapter_fixture(series, vol2, 1)

      {:ok, lv, _html} = live(conn, ~p"/serie/#{series.slug}/volume/2/chapter/1")

      html = lv |> element("button[phx-click='navigate_prev']") |> render_click()

      assert html =~ ch1.title
    end

    test "prev button disabled at first chapter of series", %{conn: conn, series: series} do
      volume = volume_fixture(series, 1)
      volumed_chapter_fixture(series, volume, 1)

      {:ok, _lv, html} = live(conn, ~p"/serie/#{series.slug}/volume/1/chapter/1")

      assert html =~ ~r/phx-click="navigate_prev"[^>]*disabled/
    end
  end
end

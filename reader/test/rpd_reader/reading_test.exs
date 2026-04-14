defmodule RpdReader.ReadingTest do
  use RpdReader.DataCase

  import Ecto.Query, only: [from: 2]

  alias RpdReader.Accounts.User
  alias RpdReader.Catalog.{Chapter, Series, Volume}
  alias RpdReader.Reading
  alias RpdReader.Reading.ReadChapter
  alias RpdReader.Repo

  # ── Fixtures ──────────────────────────────────────────────────────────────

  defp user_fixture do
    Repo.insert!(%User{
      email: "user#{System.unique_integer()}@example.com",
      confirmed_at: DateTime.utc_now(:second)
    })
  end

  defp flat_series_fixture do
    Repo.insert!(
      Series.changeset(%Series{}, %{
        slug: "flat-#{System.unique_integer([:positive])}",
        title: "Flat Series",
        format: "flat"
      })
    )
  end

  defp volumed_series_fixture do
    Repo.insert!(
      Series.changeset(%Series{}, %{
        slug: "volumed-#{System.unique_integer([:positive])}",
        title: "Volumed Series",
        format: "volumed"
      })
    )
  end

  defp flat_chapter_fixture(series, global_number) do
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

  defp volume_fixture(series, number) do
    Repo.insert!(Volume.changeset(%Volume{}, %{series_id: series.id, number: number}))
  end

  # ── mark_read/2 and mark_unread/2 ──────────────────────────────────────────

  describe "mark_read/2 and mark_unread/2" do
    test "mark_read/2 marks a chapter as read" do
      user = user_fixture()
      series = flat_series_fixture()
      chapter = flat_chapter_fixture(series, 1)

      assert :ok = Reading.mark_read(user.id, chapter.id)
      ids = Reading.list_read_chapter_ids(user.id, series.id)
      assert MapSet.member?(ids, chapter.id)
    end

    test "mark_read/2 is idempotent" do
      user = user_fixture()
      series = flat_series_fixture()
      chapter = flat_chapter_fixture(series, 1)

      assert :ok = Reading.mark_read(user.id, chapter.id)
      assert :ok = Reading.mark_read(user.id, chapter.id)
    end

    test "mark_unread/2 removes the read marker" do
      user = user_fixture()
      series = flat_series_fixture()
      chapter = flat_chapter_fixture(series, 1)

      Reading.mark_read(user.id, chapter.id)
      assert :ok = Reading.mark_unread(user.id, chapter.id)

      ids = Reading.list_read_chapter_ids(user.id, series.id)
      refute MapSet.member?(ids, chapter.id)
    end

    test "mark_unread/2 is safe when chapter was not read" do
      user = user_fixture()
      series = flat_series_fixture()
      chapter = flat_chapter_fixture(series, 1)

      assert :ok = Reading.mark_unread(user.id, chapter.id)
    end

    test "mark_read/2 on a new pair inserts a row" do
      user = user_fixture()
      series = flat_series_fixture()
      chapter = flat_chapter_fixture(series, 1)

      assert :ok = Reading.mark_read(user.id, chapter.id)

      assert Repo.one(
               from(rc in ReadChapter,
                 where: rc.user_id == ^user.id and rc.chapter_id == ^chapter.id
               )
             )
    end

    test "mark_read/2 on an existing pair is idempotent (no error, no duplicate)" do
      user = user_fixture()
      series = flat_series_fixture()
      chapter = flat_chapter_fixture(series, 1)

      Reading.mark_read(user.id, chapter.id)
      Reading.mark_read(user.id, chapter.id)

      count =
        Repo.one(
          from(rc in ReadChapter,
            where: rc.user_id == ^user.id and rc.chapter_id == ^chapter.id,
            select: count()
          )
        )

      assert count == 1
    end
  end

  # ── list_read_chapter_ids/2 ────────────────────────────────────────────────

  describe "list_read_chapter_ids/2" do
    test "returns MapSet of chapter_id integers" do
      user = user_fixture()
      series = flat_series_fixture()
      c1 = flat_chapter_fixture(series, 1)
      c2 = flat_chapter_fixture(series, 2)

      Reading.mark_read(user.id, c1.id)
      Reading.mark_read(user.id, c2.id)

      ids = Reading.list_read_chapter_ids(user.id, series.id)
      assert ids == MapSet.new([c1.id, c2.id])
    end

    test "returns empty MapSet when no chapters read" do
      user = user_fixture()
      series = flat_series_fixture()

      ids = Reading.list_read_chapter_ids(user.id, series.id)
      assert ids == MapSet.new()
    end

    test "only returns ids for the given series" do
      user = user_fixture()
      s1 = flat_series_fixture()
      s2 = flat_series_fixture()
      c1 = flat_chapter_fixture(s1, 1)
      c2 = flat_chapter_fixture(s2, 1)

      Reading.mark_read(user.id, c1.id)
      Reading.mark_read(user.id, c2.id)

      ids_s1 = Reading.list_read_chapter_ids(user.id, s1.id)
      assert MapSet.member?(ids_s1, c1.id)
      refute MapSet.member?(ids_s1, c2.id)
    end
  end

  # ── next_to_read/2 ─────────────────────────────────────────────────────────

  describe "next_to_read/2" do
    test "flat series: returns %{volume: nil, number: n} for next unread" do
      user = user_fixture()
      series = flat_series_fixture()
      c1 = flat_chapter_fixture(series, 1)
      _c2 = flat_chapter_fixture(series, 2)

      Reading.mark_read(user.id, c1.id)

      result = Reading.next_to_read(user.id, series.id)
      assert result == %{volume: nil, number: 2}
    end

    test "flat series: returns first chapter when nothing read" do
      user = user_fixture()
      series = flat_series_fixture()
      _c3 = flat_chapter_fixture(series, 3)
      _c1 = flat_chapter_fixture(series, 1)

      result = Reading.next_to_read(user.id, series.id)
      assert result == %{volume: nil, number: 1}
    end

    test "volumed series: returns %{volume: v, number: n} for next unread" do
      user = user_fixture()
      series = volumed_series_fixture()
      vol = volume_fixture(series, 1)
      c1 = volumed_chapter_fixture(series, vol, 1)
      _c2 = volumed_chapter_fixture(series, vol, 2)

      Reading.mark_read(user.id, c1.id)

      result = Reading.next_to_read(user.id, series.id)
      assert result == %{volume: 1, number: 2}
    end

    test "volumed series: returns first chapter when nothing read" do
      user = user_fixture()
      series = volumed_series_fixture()
      vol = volume_fixture(series, 7)
      _ch = volumed_chapter_fixture(series, vol, 32)

      result = Reading.next_to_read(user.id, series.id)
      assert result == %{volume: 7, number: 32}
    end

    test "volumed series: returns first chapter when all read" do
      user = user_fixture()
      series = volumed_series_fixture()
      vol = volume_fixture(series, 1)
      c1 = volumed_chapter_fixture(series, vol, 1)

      Reading.mark_read(user.id, c1.id)

      result = Reading.next_to_read(user.id, series.id)
      assert result == %{volume: 1, number: 1}
    end
  end
end

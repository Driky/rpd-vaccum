defmodule RpdReader.SeedFromFilesTest do
  use RpdReader.DataCase

  alias RpdReader.Catalog.{Chapter, Series}
  alias RpdReader.Repo
  alias RpdReader.SeedFromFiles

  describe "seed/0" do
    test "seeds series rows from chapters directory" do
      SeedFromFiles.seed()

      series = Repo.all(Series)
      slugs = Enum.map(series, & &1.slug) |> Enum.sort()
      assert "override-series" in slugs
      assert "test-series" in slugs
    end

    test "seeds chapter rows from .md files" do
      SeedFromFiles.seed()

      test_series = Repo.get_by!(Series, slug: "test-series")

      chapters =
        Repo.all(
          from(c in Chapter, where: c.series_id == ^test_series.id, order_by: c.global_number)
        )

      assert length(chapters) == 2
      assert Enum.at(chapters, 0).global_number == 1
      assert Enum.at(chapters, 0).title == "Chapter One"
      assert Enum.at(chapters, 1).global_number == 2
      assert Enum.at(chapters, 1).title == "Chapter Two"
    end

    test "chapter content_html is pre-rendered via Earmark" do
      SeedFromFiles.seed()

      test_series = Repo.get_by!(Series, slug: "test-series")
      chapter = Repo.get_by!(Chapter, series_id: test_series.id, global_number: 1)

      assert chapter.content_html =~ "<h1>"
      assert chapter.content_html =~ "Chapter One"
    end

    test "chapter word_count is non-zero" do
      SeedFromFiles.seed()

      test_series = Repo.get_by!(Series, slug: "test-series")
      chapter = Repo.get_by!(Chapter, series_id: test_series.id, global_number: 1)

      assert chapter.word_count > 0
    end

    test "seed is idempotent — running twice creates no duplicate rows" do
      SeedFromFiles.seed()
      SeedFromFiles.seed()

      series_count = Repo.aggregate(Series, :count)
      chapter_count = Repo.aggregate(Chapter, :count)

      # Only 2 series and 3 chapters total in fixtures
      assert series_count == 2
      assert chapter_count == 3
    end

    test "preserves title_override from meta.json" do
      SeedFromFiles.seed()

      override_series = Repo.get_by!(Series, slug: "override-series")
      assert override_series.title == "Overridden Title"
    end

    test "preserves synopsis_override from meta.json" do
      SeedFromFiles.seed()

      override_series = Repo.get_by!(Series, slug: "override-series")
      assert override_series.synopsis == "Overridden synopsis."
    end

    test "uses scraped title when no override present" do
      SeedFromFiles.seed()

      test_series = Repo.get_by!(Series, slug: "test-series")
      assert test_series.title == "Test Series Title"
    end
  end
end

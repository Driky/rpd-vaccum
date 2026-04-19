defmodule RpdReader.CatalogTest do
  use RpdReader.DataCase

  alias RpdReader.Catalog
  alias RpdReader.Catalog.{Chapter, Series}
  alias RpdReader.Reading
  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.ScrapeRawResult

  # ── Fixtures ──────────────────────────────────────────────────────────────

  defp series_fixture(attrs \\ %{}) do
    defaults = %{
      slug: "test-series-#{System.unique_integer([:positive])}",
      title: "Test Series",
      format: "flat"
    }

    Repo.insert!(Series.changeset(%Series{}, Map.merge(defaults, attrs)))
  end

  defp raw_result_fixture(series_id, chapter_number) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    Repo.insert!(
      ScrapeRawResult.changeset(%ScrapeRawResult{}, %{
        artifact_type: "chapter_content",
        series_id: series_id,
        chapter_number: chapter_number,
        adapter_module: "RpdReader.Scrapper.Adapters.Rapid",
        url: "https://example.com/chapter/#{chapter_number}",
        fetched_at: now
      })
    )
  end

  defp chapter_fixture(series, attrs) do
    defaults = %{
      title: "Chapter 1",
      content: "# Chapter 1\n\nContent.",
      content_html: "<h1>Chapter 1</h1><p>Content.</p>",
      series_id: series.id
    }

    merged = Map.merge(defaults, attrs)

    # Add a default global_number for flat series if not provided and not volumed
    merged =
      if Map.get(merged, :volume_id) == nil and not Map.has_key?(merged, :global_number) do
        Map.put(merged, :global_number, System.unique_integer([:positive]))
      else
        merged
      end

    Repo.insert!(Chapter.changeset(%Chapter{}, merged))
  end

  # ── list_series/0 ─────────────────────────────────────────────────────────

  describe "list_series/0" do
    test "returns empty list when no series exist" do
      assert Catalog.list_series() == []
    end

    test "returns series ordered alphabetically by slug" do
      series_fixture(%{slug: "zz-series", title: "ZZ", format: "flat"})
      series_fixture(%{slug: "aa-series", title: "AA", format: "flat"})
      series_fixture(%{slug: "mm-series", title: "MM", format: "flat"})

      slugs = Catalog.list_series() |> Enum.map(& &1.slug)
      assert slugs == ["aa-series", "mm-series", "zz-series"]
    end

    test "returns series_info maps with the required keys" do
      series_fixture(%{slug: "my-series", title: "My Series", format: "flat"})

      [info] = Catalog.list_series()

      assert %{
               slug: "my-series",
               title: "My Series",
               chapter_count: 0
             } = info

      assert Map.has_key?(info, :synopsis)
      assert Map.has_key?(info, :cover_filename)
      assert Map.has_key?(info, :cover_hue)
      assert Map.has_key?(info, :last_scraped_at)
      assert Map.has_key?(info, :last_chapter)
    end

    test "chapter_count reflects number of chapters for the series" do
      series = series_fixture(%{slug: "counted", title: "Counted", format: "flat"})
      chapter_fixture(series, %{global_number: 1})
      chapter_fixture(series, %{global_number: 2})

      [info] = Catalog.list_series()
      assert info.chapter_count == 2
    end

    test "source_urls is populated for series with saved URLs" do
      series_fixture(%{slug: "sourced-series"})
      Catalog.add_source_url("sourced-series", "https://site.com/novel/sourced-series/")

      [info] = Catalog.list_series()

      assert [%{url: "https://site.com/novel/sourced-series/"}] = info.source_urls
    end

    test "source_urls is empty list for series without URLs" do
      series_fixture(%{slug: "no-src-series"})

      [info] = Catalog.list_series()

      assert info.source_urls == []
    end

    test "genres is empty list for series with no genres" do
      series_fixture(%{slug: "no-genres-series"})

      [info] = Catalog.list_series()

      assert info.genres == []
    end

    test "genres is preloaded via series_genres join" do
      series = series_fixture(%{slug: "genre-series"})

      now = DateTime.utc_now() |> DateTime.truncate(:second)

      {1, [%{id: genre_id}]} =
        Repo.insert_all(
          "genres",
          [%{name: "Action", slug: "action", inserted_at: now, updated_at: now}],
          returning: [:id]
        )

      Repo.insert_all("series_genres", [%{series_id: series.id, genre_id: genre_id}])

      [info] = Catalog.list_series()

      assert [%{id: ^genre_id, name: "Action", slug: "action"}] = info.genres
    end

    test "multiple genres are returned for a series" do
      series = series_fixture(%{slug: "multi-genre-series"})

      now = DateTime.utc_now() |> DateTime.truncate(:second)

      {2, genres} =
        Repo.insert_all(
          "genres",
          [
            %{name: "Action", slug: "action", inserted_at: now, updated_at: now},
            %{name: "Fantasy", slug: "fantasy", inserted_at: now, updated_at: now}
          ],
          returning: [:id, :name, :slug]
        )

      Enum.each(genres, fn g ->
        Repo.insert_all("series_genres", [%{series_id: series.id, genre_id: g.id}])
      end)

      [info] = Catalog.list_series()

      genre_names = Enum.map(info.genres, & &1.name) |> Enum.sort()
      assert genre_names == ["Action", "Fantasy"]
    end

    test "genres for one series do not appear on another series" do
      series_a = series_fixture(%{slug: "series-a-genres"})
      series_b = series_fixture(%{slug: "series-b-genres"})

      now = DateTime.utc_now() |> DateTime.truncate(:second)

      {1, [%{id: genre_id}]} =
        Repo.insert_all(
          "genres",
          [%{name: "Horror", slug: "horror", inserted_at: now, updated_at: now}],
          returning: [:id]
        )

      Repo.insert_all("series_genres", [%{series_id: series_a.id, genre_id: genre_id}])

      infos = Catalog.list_series() |> Enum.sort_by(& &1.slug)

      [info_a, info_b] = infos
      assert info_a.slug == "series-a-genres"
      assert length(info_a.genres) == 1

      assert info_b.slug == "series-b-genres"
      assert info_b.genres == []
    end

    test "reparse_count is 0 for series with no raw results" do
      series_fixture(%{slug: "no-raw-reparse"})

      [info] = Catalog.list_series()
      assert info.reparse_count == 0
    end

    test "reparse_count equals raw chapters with no catalog entry" do
      series = series_fixture(%{slug: "gap-reparse"})
      raw_result_fixture(series.id, 1)
      raw_result_fixture(series.id, 2)

      [info] = Catalog.list_series()
      assert info.reparse_count == 2
    end

    test "reparse_count is 0 when all raw chapters are stored in catalog" do
      series = series_fixture(%{slug: "full-reparse"})
      chapter_fixture(series, %{global_number: 1})
      chapter_fixture(series, %{global_number: 2})
      raw_result_fixture(series.id, 1)
      raw_result_fixture(series.id, 2)

      [info] = Catalog.list_series()
      assert info.reparse_count == 0
    end

    test "missing_chapter_count is 0 for flat series with no chapters" do
      series_fixture(%{slug: "miss-zero-0ch", format: "flat"})

      [info] = Catalog.list_series()
      assert info.missing_chapter_count == 0
    end

    test "missing_chapter_count is 0 for flat series with one chapter" do
      series = series_fixture(%{slug: "miss-zero-1ch", format: "flat"})
      chapter_fixture(series, %{global_number: 1})

      [info] = Catalog.list_series()
      assert info.missing_chapter_count == 0
    end

    test "missing_chapter_count is 0 for flat series with no gap" do
      series = series_fixture(%{slug: "miss-no-gap", format: "flat"})
      chapter_fixture(series, %{global_number: 1})
      chapter_fixture(series, %{global_number: 2})
      chapter_fixture(series, %{global_number: 3})

      [info] = Catalog.list_series()
      assert info.missing_chapter_count == 0
    end

    test "missing_chapter_count equals gap count for flat series with a gap" do
      series = series_fixture(%{slug: "miss-gap", format: "flat"})
      chapter_fixture(series, %{global_number: 1})
      chapter_fixture(series, %{global_number: 2})
      chapter_fixture(series, %{global_number: 3})
      chapter_fixture(series, %{global_number: 5})
      chapter_fixture(series, %{global_number: 6})

      [info] = Catalog.list_series()
      assert info.missing_chapter_count == 1
    end

    test "missing_chapter_count is 0 for volumed series" do
      series = series_fixture(%{slug: "miss-volumed", format: "volumed"})
      {:ok, vol} = Catalog.create_volume(series, %{number: 1, title: "Vol 1"})
      chapter_fixture(series, %{volume_id: vol.id, volume_number: 1, title: "V1C1"})
      chapter_fixture(series, %{volume_id: vol.id, volume_number: 3, title: "V1C3"})

      [info] = Catalog.list_series()
      assert info.missing_chapter_count == 0
    end
  end

  # ── get_series_meta/1 ──────────────────────────────────────────────────────

  describe "get_series_meta/1" do
    test "returns series_info map for existing series" do
      series_fixture(%{
        slug: "my-slug",
        title: "My Title",
        format: "flat",
        synopsis: "A synopsis"
      })

      info = Catalog.get_series_meta("my-slug")

      assert info.slug == "my-slug"
      assert info.title == "My Title"
      assert info.synopsis == "A synopsis"
    end

    test "returns nil when series does not exist" do
      assert Catalog.get_series_meta("no-such-series") == nil
    end

    test "includes reparse_count in returned map" do
      series_fixture(%{slug: "meta-reparse-zero"})

      info = Catalog.get_series_meta("meta-reparse-zero")
      assert Map.has_key?(info, :reparse_count)
      assert info.reparse_count == 0
    end

    test "reparse_count reflects gap for single-series path" do
      series = series_fixture(%{slug: "meta-gap-reparse"})
      raw_result_fixture(series.id, 1)
      raw_result_fixture(series.id, 2)

      info = Catalog.get_series_meta("meta-gap-reparse")
      assert info.reparse_count == 2
    end

    test "missing_chapter_count is 0 for flat series with no gap via get_series_meta" do
      series = series_fixture(%{slug: "meta-miss-zero", format: "flat"})
      chapter_fixture(series, %{global_number: 1})
      chapter_fixture(series, %{global_number: 2})

      info = Catalog.get_series_meta("meta-miss-zero")
      assert info.missing_chapter_count == 0
    end

    test "missing_chapter_count reflects gap for flat series via get_series_meta" do
      series = series_fixture(%{slug: "meta-miss-gap", format: "flat"})
      chapter_fixture(series, %{global_number: 1})
      chapter_fixture(series, %{global_number: 2})
      chapter_fixture(series, %{global_number: 4})

      info = Catalog.get_series_meta("meta-miss-gap")
      assert info.missing_chapter_count == 1
    end
  end

  # ── list_chapters/1 ───────────────────────────────────────────────────────

  describe "list_chapters/1" do
    test "returns empty list when series has no chapters" do
      series_fixture(%{slug: "no-chapters", title: "No Chapters", format: "flat"})
      assert Catalog.list_chapters("no-chapters") == []
    end

    test "returns empty list for unknown series" do
      assert Catalog.list_chapters("nonexistent") == []
    end

    test "returns chapters ordered by global_number ascending" do
      series = series_fixture(%{slug: "ordered", title: "Ordered", format: "flat"})
      chapter_fixture(series, %{global_number: 3, title: "Three"})
      chapter_fixture(series, %{global_number: 1, title: "One"})
      chapter_fixture(series, %{global_number: 2, title: "Two"})

      chapters = Catalog.list_chapters("ordered")
      assert Enum.map(chapters, & &1.number) == [1, 2, 3]
    end

    test "returns maps with number and title keys" do
      series = series_fixture(%{slug: "titled", title: "Titled", format: "flat"})
      chapter_fixture(series, %{global_number: 1, title: "Chapter One"})

      [chapter] = Catalog.list_chapters("titled")
      assert %{number: 1, title: "Chapter One"} = chapter
    end

    test "returned maps include :id and :volume_number keys" do
      series = series_fixture(%{slug: "with-id", title: "With ID", format: "flat"})
      chapter_fixture(series, %{global_number: 1, title: "Chapter 1"})

      [chapter] = Catalog.list_chapters("with-id")
      assert Map.has_key?(chapter, :id)
      assert is_integer(chapter.id)
      assert Map.has_key?(chapter, :volume_number)
      assert chapter.volume_number == nil
    end

    test "flat chapters have :volume_number nil" do
      series = series_fixture(%{slug: "flat-vol", title: "Flat", format: "flat"})
      chapter_fixture(series, %{global_number: 1, title: "Ch 1"})

      [chapter] = Catalog.list_chapters("flat-vol")
      assert chapter.volume_number == nil
    end

    test "volumed chapters include volume number and are sorted by (volume, chapter)" do
      series = series_fixture(%{slug: "volumed-sort", title: "Volumed", format: "volumed"})
      {:ok, vol1} = Catalog.create_volume(series, %{number: 1, title: "Vol 1"})
      {:ok, vol2} = Catalog.create_volume(series, %{number: 2, title: "Vol 2"})

      chapter_fixture(series, %{volume_id: vol2.id, volume_number: 1, title: "Vol 2 Ch 1"})
      chapter_fixture(series, %{volume_id: vol1.id, volume_number: 2, title: "Vol 1 Ch 2"})
      chapter_fixture(series, %{volume_id: vol1.id, volume_number: 1, title: "Vol 1 Ch 1"})

      chapters = Catalog.list_chapters("volumed-sort")
      assert Enum.map(chapters, & &1.title) == ["Vol 1 Ch 1", "Vol 1 Ch 2", "Vol 2 Ch 1"]
    end

    test "volumed chapters have volume_number set to the volume's number" do
      series = series_fixture(%{slug: "vol-num", title: "Vol Num", format: "volumed"})
      {:ok, vol7} = Catalog.create_volume(series, %{number: 7, title: "Vol 7"})
      chapter_fixture(series, %{volume_id: vol7.id, volume_number: 32, title: "Ch 32"})

      [chapter] = Catalog.list_chapters("vol-num")
      assert chapter.volume_number == 7
      assert chapter.number == 32
    end
  end

  # ── list_chapters_with_gaps/1 ─────────────────────────────────────────────

  describe "list_chapters_with_gaps/1" do
    test "returns empty list for series with no chapters" do
      series_fixture(%{slug: "gaps-empty", format: "flat"})
      assert Catalog.list_chapters_with_gaps("gaps-empty") == []
    end

    test "returns empty list for unknown series" do
      assert Catalog.list_chapters_with_gaps("nonexistent-gaps") == []
    end

    test "flat series with no gap matches list_chapters/1" do
      series = series_fixture(%{slug: "gaps-no-gap", format: "flat"})
      chapter_fixture(series, %{global_number: 1, title: "Ch 1"})
      chapter_fixture(series, %{global_number: 2, title: "Ch 2"})
      chapter_fixture(series, %{global_number: 3, title: "Ch 3"})

      assert Catalog.list_chapters_with_gaps("gaps-no-gap") ==
               Catalog.list_chapters("gaps-no-gap")
    end

    test "flat series with gap returns placeholder at correct position" do
      series = series_fixture(%{slug: "gaps-with-gap", format: "flat"})
      chapter_fixture(series, %{global_number: 1, title: "Ch 1"})
      chapter_fixture(series, %{global_number: 2, title: "Ch 2"})
      chapter_fixture(series, %{global_number: 4, title: "Ch 4"})

      result = Catalog.list_chapters_with_gaps("gaps-with-gap")
      numbers = Enum.map(result, & &1.number)
      assert numbers == [1, 2, 3, 4]

      placeholder = Enum.at(result, 2)
      assert placeholder == %{missing: true, number: 3}
    end

    test "placeholder is non-interactable: has missing: true and number only" do
      series = series_fixture(%{slug: "gaps-placeholder", format: "flat"})
      chapter_fixture(series, %{global_number: 1, title: "Ch 1"})
      chapter_fixture(series, %{global_number: 3, title: "Ch 3"})

      result = Catalog.list_chapters_with_gaps("gaps-placeholder")
      [_ch1, placeholder, _ch3] = result

      assert placeholder.missing == true
      assert placeholder.number == 2
      refute Map.has_key?(placeholder, :id)
      refute Map.has_key?(placeholder, :title)
    end

    test "volumed series returns same as list_chapters/1" do
      series = series_fixture(%{slug: "gaps-volumed", format: "volumed"})
      {:ok, vol} = Catalog.create_volume(series, %{number: 1, title: "Vol 1"})
      chapter_fixture(series, %{volume_id: vol.id, volume_number: 1, title: "V1C1"})
      chapter_fixture(series, %{volume_id: vol.id, volume_number: 3, title: "V1C3"})

      assert Catalog.list_chapters_with_gaps("gaps-volumed") ==
               Catalog.list_chapters("gaps-volumed")
    end
  end

  # ── get_chapter/2 and get_chapter/3 ─────────────────────────────────────────────────────────

  describe "get_chapter/2 (flat series)" do
    test "returns chapter map when found" do
      series = series_fixture(%{slug: "found", title: "Found", format: "flat"})

      chapter_fixture(series, %{
        global_number: 5,
        title: "Chapter Five",
        content: "# Chapter Five\n\nBody.",
        content_html: "<h1>Chapter Five</h1><p>Body.</p>"
      })

      result = Catalog.get_chapter("found", 5)

      assert %{number: 5, title: "Chapter Five", html: "<h1>Chapter Five</h1><p>Body.</p>"} =
               result
    end

    test "returned map includes :id" do
      series = series_fixture(%{slug: "ch-id-flat", title: "Flat", format: "flat"})
      chapter_fixture(series, %{global_number: 1, title: "Ch 1"})

      result = Catalog.get_chapter("ch-id-flat", 1)
      assert Map.has_key?(result, :id)
      assert is_integer(result.id)
    end

    test "returns nil when chapter does not exist" do
      series_fixture(%{slug: "empty-series", title: "Empty", format: "flat"})
      assert Catalog.get_chapter("empty-series", 1) == nil
    end

    test "returns nil when series does not exist" do
      assert Catalog.get_chapter("no-such-series", 1) == nil
    end
  end

  describe "get_chapter/3 (volumed series)" do
    test "returns chapter for correct (slug, volume_number, chapter_within_volume)" do
      series = series_fixture(%{slug: "vol-series", title: "Volumed", format: "volumed"})
      {:ok, vol} = Catalog.create_volume(series, %{number: 7, title: "Vol 7"})

      chapter_fixture(series, %{
        volume_id: vol.id,
        volume_number: 32,
        title: "Volume 7 Chapter 32",
        content: "# Vol 7 Ch 32\n\nContent.",
        content_html: "<h1>Vol 7 Ch 32</h1><p>Content.</p>"
      })

      result = Catalog.get_chapter("vol-series", 7, 32)

      assert result != nil
      assert result.title == "Volume 7 Chapter 32"
      assert result.number == 32
      assert result.volume_number == 7
      assert result.html == "<h1>Vol 7 Ch 32</h1><p>Content.</p>"
      assert is_integer(result.id)
    end

    test "returns nil when volume does not exist" do
      series_fixture(%{slug: "no-vol", title: "No Vol", format: "volumed"})
      assert Catalog.get_chapter("no-vol", 99, 1) == nil
    end

    test "returns nil when chapter does not exist in volume" do
      series = series_fixture(%{slug: "empty-vol", title: "Empty Vol", format: "volumed"})
      {:ok, vol} = Catalog.create_volume(series, %{number: 1})
      chapter_fixture(series, %{volume_id: vol.id, volume_number: 1, title: "Ch 1"})

      assert Catalog.get_chapter("empty-vol", 1, 99) == nil
    end

    test "returns nil when series does not exist" do
      assert Catalog.get_chapter("no-series", 1, 1) == nil
    end
  end

  # ── get_prev_chapter/2 and get_next_chapter/2 ─────────────────────────────

  describe "get_prev_chapter/2 and get_next_chapter/2" do
    test "returns nil when chapter is the first in a flat series" do
      series = series_fixture(%{slug: "flat-nav", title: "Flat Nav", format: "flat"})
      c1 = chapter_fixture(series, %{global_number: 1, title: "Ch 1"})
      _c2 = chapter_fixture(series, %{global_number: 2, title: "Ch 2"})

      assert Catalog.get_prev_chapter("flat-nav", c1.id) == nil
    end

    test "returns nil when chapter is the last in a flat series" do
      series = series_fixture(%{slug: "flat-nav2", title: "Flat Nav2", format: "flat"})
      _c1 = chapter_fixture(series, %{global_number: 1, title: "Ch 1"})
      c2 = chapter_fixture(series, %{global_number: 2, title: "Ch 2"})

      assert Catalog.get_next_chapter("flat-nav2", c2.id) == nil
    end

    test "returns previous chapter in a flat series" do
      series = series_fixture(%{slug: "flat-prev", title: "Flat Prev", format: "flat"})
      c1 = chapter_fixture(series, %{global_number: 1, title: "Ch 1"})
      c2 = chapter_fixture(series, %{global_number: 2, title: "Ch 2"})

      prev = Catalog.get_prev_chapter("flat-prev", c2.id)
      assert prev != nil
      assert prev.id == c1.id
    end

    test "returns next chapter in a flat series" do
      series = series_fixture(%{slug: "flat-next", title: "Flat Next", format: "flat"})
      c1 = chapter_fixture(series, %{global_number: 1, title: "Ch 1"})
      c2 = chapter_fixture(series, %{global_number: 2, title: "Ch 2"})

      nxt = Catalog.get_next_chapter("flat-next", c1.id)
      assert nxt != nil
      assert nxt.id == c2.id
    end

    test "crosses volume boundary for volumed series (next)" do
      series = series_fixture(%{slug: "vol-nav", title: "Vol Nav", format: "volumed"})
      {:ok, vol1} = Catalog.create_volume(series, %{number: 1, title: "Vol 1"})
      {:ok, vol2} = Catalog.create_volume(series, %{number: 2, title: "Vol 2"})
      _c1_v1 = chapter_fixture(series, %{volume_id: vol1.id, volume_number: 1, title: "V1C1"})
      last_v1 = chapter_fixture(series, %{volume_id: vol1.id, volume_number: 2, title: "V1C2"})
      first_v2 = chapter_fixture(series, %{volume_id: vol2.id, volume_number: 1, title: "V2C1"})

      nxt = Catalog.get_next_chapter("vol-nav", last_v1.id)
      assert nxt != nil
      assert nxt.id == first_v2.id
    end

    test "crosses volume boundary for volumed series (prev)" do
      series = series_fixture(%{slug: "vol-nav2", title: "Vol Nav2", format: "volumed"})
      {:ok, vol1} = Catalog.create_volume(series, %{number: 1, title: "Vol 1"})
      {:ok, vol2} = Catalog.create_volume(series, %{number: 2, title: "Vol 2"})
      last_v1 = chapter_fixture(series, %{volume_id: vol1.id, volume_number: 5, title: "V1C5"})
      first_v2 = chapter_fixture(series, %{volume_id: vol2.id, volume_number: 1, title: "V2C1"})

      prev = Catalog.get_prev_chapter("vol-nav2", first_v2.id)
      assert prev != nil
      assert prev.id == last_v1.id
    end

    test "returns nil at first chapter of volumed series" do
      series = series_fixture(%{slug: "vol-first", title: "Vol First", format: "volumed"})
      {:ok, vol} = Catalog.create_volume(series, %{number: 1})
      first = chapter_fixture(series, %{volume_id: vol.id, volume_number: 1, title: "First"})

      assert Catalog.get_prev_chapter("vol-first", first.id) == nil
    end

    test "returns nil at last chapter of volumed series" do
      series = series_fixture(%{slug: "vol-last", title: "Vol Last", format: "volumed"})
      {:ok, vol} = Catalog.create_volume(series, %{number: 1})
      last = chapter_fixture(series, %{volume_id: vol.id, volume_number: 1, title: "Last"})

      assert Catalog.get_next_chapter("vol-last", last.id) == nil
    end
  end

  # ── create_series/1 ───────────────────────────────────────────────────────

  describe "create_series/1" do
    test "creates a series with valid attrs" do
      assert {:ok, series} =
               Catalog.create_series(%{slug: "new-series", title: "New Series", format: "flat"})

      assert series.slug == "new-series"
      assert series.title == "New Series"
    end

    test "returns error on duplicate slug" do
      Catalog.create_series(%{slug: "dup", title: "First", format: "flat"})

      assert {:error, changeset} =
               Catalog.create_series(%{slug: "dup", title: "Second", format: "flat"})

      assert %{slug: ["has already been taken"]} = errors_on(changeset)
    end

    test "returns error when slug is blank" do
      assert {:error, changeset} = Catalog.create_series(%{title: "Title", format: "flat"})
      assert %{slug: ["can't be blank"]} = errors_on(changeset)
    end
  end

  # ── create_volume/2 ───────────────────────────────────────────────────────

  describe "create_volume/2" do
    test "creates a volume for a volumed series" do
      series = series_fixture(%{slug: "volumed", title: "Volumed", format: "volumed"})

      assert {:ok, volume} = Catalog.create_volume(series, %{number: 1, title: "Vol 1"})
      assert volume.number == 1
      assert volume.series_id == series.id
    end

    test "returns error on duplicate volume number within a series" do
      series = series_fixture(%{slug: "v-dup", title: "V Dup", format: "volumed"})
      Catalog.create_volume(series, %{number: 1})

      assert {:error, changeset} = Catalog.create_volume(series, %{number: 1})
      assert %{number: ["has already been taken"]} = errors_on(changeset)
    end

    test "returns error when trying to add volume to flat series" do
      series = series_fixture(%{slug: "flat-no-vol", title: "Flat", format: "flat"})
      assert {:error, :flat_series} = Catalog.create_volume(series, %{number: 1})
    end
  end

  # ── create_chapter/3 ──────────────────────────────────────────────────────

  describe "create_chapter/3" do
    test "creates a chapter successfully" do
      series = series_fixture(%{slug: "ch-create", title: "Ch Create", format: "flat"})

      attrs = %{
        global_number: 1,
        title: "Chapter 1",
        content: "# Chapter 1\n\nHello.",
        content_html: "<h1>Chapter 1</h1><p>Hello.</p>",
        source: "pdf"
      }

      assert {:ok, chapter} = Catalog.create_chapter(series, nil, attrs)
      assert chapter.global_number == 1
      assert chapter.series_id == series.id
    end

    test "returns error on duplicate global_number within series" do
      series = series_fixture(%{slug: "ch-dup", title: "Ch Dup", format: "flat"})

      attrs = %{
        global_number: 1,
        title: "Ch 1",
        content: "content",
        content_html: "<p>content</p>"
      }

      Catalog.create_chapter(series, nil, attrs)

      assert {:error, changeset} = Catalog.create_chapter(series, nil, attrs)
      assert %{series_id: ["has already been taken"]} = errors_on(changeset)
    end

    test "creates chapter with volume_id when volume provided" do
      series = series_fixture(%{slug: "ch-vol", title: "Ch Vol", format: "volumed"})
      {:ok, volume} = Catalog.create_volume(series, %{number: 1})

      attrs = %{
        global_number: 1,
        title: "Ch 1",
        content: "content",
        content_html: "<p>content</p>"
      }

      assert {:ok, chapter} = Catalog.create_chapter(series, volume, attrs)
      assert chapter.volume_id == volume.id
    end

    test "global_number is optional for volumed series" do
      series = series_fixture(%{slug: "vol-no-gnum", title: "Vol No Gnum", format: "volumed"})
      {:ok, volume} = Catalog.create_volume(series, %{number: 1})

      attrs = %{
        volume_number: 1,
        title: "Vol 1 Ch 1",
        content: "content",
        content_html: "<p>content</p>"
      }

      assert {:ok, chapter} = Catalog.create_chapter(series, volume, attrs)
      assert chapter.global_number == nil
      assert chapter.volume_number == 1
    end

    test "global_number is required for flat series" do
      series = series_fixture(%{slug: "flat-no-gnum", title: "Flat No Gnum", format: "flat"})

      attrs = %{
        title: "Ch 1",
        content: "content",
        content_html: "<p>content</p>"
      }

      assert {:error, changeset} = Catalog.create_chapter(series, nil, attrs)
      assert %{global_number: ["can't be blank"]} = errors_on(changeset)
    end

    test "unique constraint per format: duplicate (volume_id, volume_number) rejected" do
      series = series_fixture(%{slug: "vol-dup", title: "Vol Dup", format: "volumed"})
      {:ok, volume} = Catalog.create_volume(series, %{number: 1})

      attrs = %{
        volume_number: 1,
        title: "Ch 1",
        content: "content",
        content_html: "<p>content</p>"
      }

      {:ok, _} = Catalog.create_chapter(series, volume, attrs)

      assert {:error, changeset} = Catalog.create_chapter(series, volume, attrs)
      assert %{series_id: ["has already been taken"]} = errors_on(changeset)
    end
  end

  # ── update_chapter/2 ──────────────────────────────────────────────────────

  describe "update_chapter/2" do
    test "updates title, content, content_html, word_count, and source" do
      series = series_fixture(%{slug: "ch-update", title: "Ch Update", format: "flat"})
      chapter = chapter_fixture(series, %{global_number: 1, title: "Old Title", word_count: 5})

      attrs = %{
        title: "New Title",
        content: "# New\n\nNew content here.",
        content_html: "<h1>New</h1><p>New content here.</p>",
        word_count: 10,
        source: "pdf"
      }

      assert {:ok, updated} = Catalog.update_chapter(chapter, attrs)
      assert updated.title == "New Title"
      assert updated.content == "# New\n\nNew content here."
      assert updated.content_html == "<h1>New</h1><p>New content here.</p>"
      assert updated.word_count == 10
      assert updated.source == "pdf"
    end

    test "preserves the chapter id after update" do
      series = series_fixture(%{slug: "ch-id-preserve", title: "Ch ID", format: "flat"})
      chapter = chapter_fixture(series, %{global_number: 2, title: "Original"})
      original_id = chapter.id

      attrs = %{
        title: "Updated",
        content: "Updated content.",
        content_html: "<p>Updated content.</p>",
        word_count: 2,
        source: "pdf"
      }

      assert {:ok, updated} = Catalog.update_chapter(chapter, attrs)
      assert updated.id == original_id
    end

    test "returns error changeset when required field is missing" do
      series = series_fixture(%{slug: "ch-update-err", title: "Ch Err", format: "flat"})
      chapter = chapter_fixture(series, %{global_number: 3, title: "Has Title"})

      assert {:error, changeset} = Catalog.update_chapter(chapter, %{title: nil})
      assert %{title: ["can't be blank"]} = errors_on(changeset)
    end
  end

  # ── last_chapter_number/1 ─────────────────────────────────────────────────

  describe "last_chapter_number/1" do
    test "returns max global_number for a series with chapters" do
      series = series_fixture(%{slug: "last-ch", title: "Last Ch", format: "flat"})
      chapter_fixture(series, %{global_number: 10, title: "Ch 10"})
      chapter_fixture(series, %{global_number: 47, title: "Ch 47"})
      chapter_fixture(series, %{global_number: 3, title: "Ch 3"})

      assert Catalog.last_chapter_number("last-ch") == 47
    end

    test "returns 0 for a series with no chapters" do
      series_fixture(%{slug: "no-ch-yet", title: "No Ch", format: "flat"})
      assert Catalog.last_chapter_number("no-ch-yet") == 0
    end

    test "returns 0 for an unknown series" do
      assert Catalog.last_chapter_number("totally-unknown") == 0
    end
  end

  # ── upsert_series/1 ───────────────────────────────────────────────────────

  describe "upsert_series/1" do
    test "inserts a new series with source=scraped and format=flat" do
      assert {:ok, series} =
               Catalog.upsert_series(%{
                 slug: "new-scraped",
                 title: "New Scraped",
                 synopsis: "A synopsis"
               })

      assert series.slug == "new-scraped"
      assert series.title == "New Scraped"
      assert series.synopsis == "A synopsis"
      assert series.source == "scraped"
      assert series.format == "flat"
    end

    test "updates title and synopsis when slug already exists" do
      series_fixture(%{
        slug: "existing-s",
        title: "Old Title",
        synopsis: "Old synopsis",
        format: "flat"
      })

      assert {:ok, updated} =
               Catalog.upsert_series(%{
                 slug: "existing-s",
                 title: "New Title",
                 synopsis: "New synopsis"
               })

      assert updated.title == "New Title"
      assert updated.synopsis == "New synopsis"
    end

    test "does not overwrite format on conflict" do
      series_fixture(%{slug: "volumed-s", title: "Volumed", format: "volumed"})

      {:ok, updated} =
        Catalog.upsert_series(%{slug: "volumed-s", title: "Updated", synopsis: nil})

      assert updated.format == "volumed"
    end

    test "does not overwrite pdf_processor on conflict" do
      Repo.insert!(
        Series.changeset(%Series{}, %{
          slug: "proc-s",
          title: "Proc Series",
          format: "flat",
          pdf_processor: "RpdReader.PdfProcessor.Custom"
        })
      )

      {:ok, updated} = Catalog.upsert_series(%{slug: "proc-s", title: "Updated", synopsis: nil})

      assert updated.pdf_processor == "RpdReader.PdfProcessor.Custom"
    end
  end

  # ── upsert_scraped_chapter/2 ──────────────────────────────────────────────

  describe "upsert_scraped_chapter/2" do
    test "inserts a new chapter with rendered content_html, source=scraped, volume_id=nil" do
      series = series_fixture(%{slug: "scrape-ins", title: "Scrape Ins", format: "flat"})

      attrs = %{number: 1, title: "Chapter One", content: "Hello world.", word_count: 2}

      assert {:ok, chapter} = Catalog.upsert_scraped_chapter(series, attrs)

      assert chapter.global_number == 1
      assert chapter.title == "Chapter One"
      assert chapter.content == "Hello world."
      assert chapter.word_count == 2
      assert chapter.source == "scraped"
      assert chapter.volume_id == nil
      assert chapter.series_id == series.id
      assert is_binary(chapter.content_html)
      assert String.contains?(chapter.content_html, "Hello world")
    end

    test "updates existing chapter on (series_id, global_number) conflict" do
      series = series_fixture(%{slug: "scrape-upd", title: "Scrape Upd", format: "flat"})

      chapter_fixture(series, %{
        global_number: 5,
        title: "Old Title",
        content: "old",
        content_html: "<p>old</p>"
      })

      attrs = %{number: 5, title: "New Title", content: "New content.", word_count: 2}

      assert {:ok, updated} = Catalog.upsert_scraped_chapter(series, attrs)

      assert updated.title == "New Title"
      assert updated.content == "New content."
      assert String.contains?(updated.content_html, "New content")
    end

    test "does not crash when content contains angle-bracket character names" do
      series = series_fixture(%{slug: "earmark-crash", title: "Earmark Crash", format: "flat"})

      # Content with a raw angle-bracket character name that confuses Earmark
      # (the scrapper fix will prevent this in practice, but the reader must be defensive)
      attrs = %{
        number: 678,
        title: "The Meeting",
        content: "<Gluttony> looked at the adventurer.",
        word_count: 6
      }

      assert {:ok, chapter} = Catalog.upsert_scraped_chapter(series, attrs)
      assert is_binary(chapter.content_html)
      assert chapter.content_html != ""
    end

    test "upsert does not duplicate: only one chapter exists after insert then update" do
      series = series_fixture(%{slug: "scrape-nodup", title: "No Dup", format: "flat"})
      attrs = %{number: 1, title: "Ch 1", content: "content", word_count: 1}

      {:ok, _} = Catalog.upsert_scraped_chapter(series, attrs)
      {:ok, _} = Catalog.upsert_scraped_chapter(series, %{attrs | title: "Ch 1 Updated"})

      chapters = Repo.all(from(c in Chapter, where: c.series_id == ^series.id))
      assert length(chapters) == 1
      assert hd(chapters).title == "Ch 1 Updated"
    end
  end

  # ── delete_chapter/1 ──────────────────────────────────────────────────────

  describe "delete_chapter/1" do
    test "removes the chapter from the database" do
      series = series_fixture(%{slug: "del-ch", title: "Del Ch", format: "flat"})
      chapter = chapter_fixture(series, %{global_number: 1, title: "To Delete"})

      {:ok, _} = Catalog.delete_chapter(chapter.id)

      assert Repo.get(Chapter, chapter.id) == nil
    end

    test "returns {:ok, chapter}" do
      series = series_fixture(%{slug: "del-ret", title: "Del Ret", format: "flat"})
      chapter = chapter_fixture(series, %{global_number: 1, title: "Return Me"})

      assert {:ok, deleted} = Catalog.delete_chapter(chapter.id)
      assert deleted.id == chapter.id
    end

    test "cascade-deletes read_chapters rows for that chapter" do
      series = series_fixture(%{slug: "del-cascade", title: "Del Cascade", format: "flat"})
      chapter = chapter_fixture(series, %{global_number: 1, title: "Progress Chapter"})

      user = RpdReader.AccountsFixtures.user_fixture()
      Reading.mark_read(user.id, chapter.id)

      assert MapSet.member?(Reading.list_read_chapter_ids(user.id, series.id), chapter.id)

      {:ok, _} = Catalog.delete_chapter(chapter.id)

      refute MapSet.member?(Reading.list_read_chapter_ids(user.id, series.id), chapter.id)
    end

    test "raises on unknown ID" do
      assert_raise Ecto.NoResultsError, fn ->
        Catalog.delete_chapter(0)
      end
    end
  end

  # ── add_source_url/2 ──────────────────────────────────────────────────────

  describe "add_source_url/2" do
    test "inserts a new source URL for a known series" do
      series = series_fixture(%{slug: "add-url-series"})

      assert {:ok, source} =
               Catalog.add_source_url("add-url-series", "https://site.com/novel/test/")

      assert source.url == "https://site.com/novel/test/"
      assert source.series_id == series.id
      assert source.last_used_at != nil
    end

    test "updates last_used_at on duplicate URL" do
      series_fixture(%{slug: "dup-url-series"})
      url = "https://site.com/novel/dup/"

      {:ok, first} = Catalog.add_source_url("dup-url-series", url)
      # Ensure at least 1 second passes so timestamps differ
      Process.sleep(1_100)
      {:ok, second} = Catalog.add_source_url("dup-url-series", url)

      assert second.id == first.id
      assert DateTime.compare(second.last_used_at, first.last_used_at) == :gt
    end

    test "returns error for unknown series slug" do
      assert {:error, :not_found} = Catalog.add_source_url("no-such-series", "https://x.com/")
    end
  end

  # ── get_series!/1 ─────────────────────────────────────────────────────────

  describe "get_series!/1" do
    test "returns the series when id exists" do
      series = series_fixture(%{slug: "get-series-exists"})
      result = Catalog.get_series!(series.id)
      assert result.id == series.id
      assert result.slug == "get-series-exists"
    end

    test "raises Ecto.NoResultsError when id does not exist" do
      assert_raise Ecto.NoResultsError, fn ->
        Catalog.get_series!(0)
      end
    end
  end

  # ── get_volume_by!/2 ──────────────────────────────────────────────────────

  describe "get_volume_by!/2" do
    test "returns the volume when series_id and number match" do
      series = series_fixture(%{slug: "get-vol-exists", format: "volumed"})
      {:ok, volume} = Catalog.create_volume(series, %{number: 3})
      result = Catalog.get_volume_by!(series.id, 3)
      assert result.id == volume.id
      assert result.number == 3
    end

    test "raises Ecto.NoResultsError when no match" do
      series = series_fixture(%{slug: "get-vol-missing", format: "volumed"})

      assert_raise Ecto.NoResultsError, fn ->
        Catalog.get_volume_by!(series.id, 99)
      end
    end
  end

  # ── list_source_urls/1 ────────────────────────────────────────────────────

  describe "list_source_urls/1" do
    test "returns URLs sorted by last_used_at descending" do
      series_fixture(%{slug: "list-urls-series"})

      {:ok, s1} = Catalog.add_source_url("list-urls-series", "https://site1.com/")
      Process.sleep(1_100)
      {:ok, s2} = Catalog.add_source_url("list-urls-series", "https://site2.com/")

      urls = Catalog.list_source_urls("list-urls-series")

      assert [%{url: url1}, %{url: url2}] = urls
      assert url1 == s2.url
      assert url2 == s1.url
    end

    test "returns empty list for series with no source URLs" do
      series_fixture(%{slug: "no-urls-series"})

      assert Catalog.list_source_urls("no-urls-series") == []
    end

    test "returns empty list for unknown series" do
      assert Catalog.list_source_urls("ghost-series") == []
    end
  end
end

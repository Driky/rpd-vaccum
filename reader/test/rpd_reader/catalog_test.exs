defmodule RpdReader.CatalogTest do
  use RpdReader.DataCase

  alias RpdReader.Catalog
  alias RpdReader.Catalog.{Chapter, Series}
  alias RpdReader.Repo

  # ── Fixtures ──────────────────────────────────────────────────────────────

  defp series_fixture(attrs \\ %{}) do
    defaults = %{
      slug: "test-series-#{System.unique_integer([:positive])}",
      title: "Test Series",
      format: "flat"
    }

    Repo.insert!(Series.changeset(%Series{}, Map.merge(defaults, attrs)))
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

  # ── get_chapter/2 ─────────────────────────────────────────────────────────

  describe "get_chapter/2" do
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

    test "returns nil when chapter does not exist" do
      series_fixture(%{slug: "empty-series", title: "Empty", format: "flat"})
      assert Catalog.get_chapter("empty-series", 1) == nil
    end

    test "returns nil when series does not exist" do
      assert Catalog.get_chapter("no-such-series", 1) == nil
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
  end
end

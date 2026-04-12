defmodule RpdReader.Scrapper.Adapters.MadaraTest do
  use ExUnit.Case, async: true

  alias RpdReader.Scrapper.Adapters.Madara

  @fixtures_dir Path.expand("../../../support/fixtures/scrapper", __DIR__)

  defp fixture(name), do: File.read!(Path.join(@fixtures_dir, name))

  describe "parse_series_meta/1" do
    test "extracts title from .post-title h1" do
      html = fixture("madara_series_meta.html")

      assert {:ok, meta} = Madara.parse_series_meta(html)
      assert meta.title == "The Reincarnated Assassin is a Genius Swordsman"
    end

    test "extracts synopsis from .summary__content" do
      html = fixture("madara_series_meta.html")

      assert {:ok, meta} = Madara.parse_series_meta(html)
      assert meta.synopsis =~ "Raon Zieghart"
    end

    test "extracts cover_url from .summary_image img" do
      html = fixture("madara_series_meta.html")

      assert {:ok, meta} = Madara.parse_series_meta(html)

      assert meta.cover_url ==
               "https://webnoveltranslations.com/wp-content/uploads/traigs-cover.jpg"
    end

    test "returns nil cover_url when .summary_image has no img" do
      html = fixture("madara_series_meta_no_cover.html")

      assert {:ok, meta} = Madara.parse_series_meta(html)
      assert is_nil(meta.cover_url)
    end

    test "extracts genres from .genres-content a elements" do
      html = fixture("madara_series_meta.html")

      assert {:ok, meta} = Madara.parse_series_meta(html)
      assert meta.genres == ["Action", "Fantasy", "Reincarnation"]
    end
  end

  describe "parse_chapter_list/1" do
    test "extracts chapter number from bare /chapter-N/ URL" do
      html = fixture("madara_chapter_list.html")

      assert {:ok, chapters} = Madara.parse_chapter_list(html)

      ch1 = Enum.find(chapters, &(&1.url =~ "chapter-1/"))
      assert ch1.chapter_number == 1
    end

    test "extracts chapter number from slug /chapter-N-title/ URL" do
      html = fixture("madara_chapter_list.html")

      assert {:ok, chapters} = Madara.parse_chapter_list(html)

      ch55 = Enum.find(chapters, &(&1.url =~ "chapter-55"))
      assert ch55.chapter_number == 55
    end

    test "extracts chapter number from version-suffix /chapter-Nv2/ URL" do
      html = fixture("madara_chapter_list.html")

      assert {:ok, chapters} = Madara.parse_chapter_list(html)

      ch820 = Enum.find(chapters, &(&1.url =~ "chapter-820"))
      assert ch820.chapter_number == 820
    end

    test "result is sorted ascending by chapter_number" do
      html = fixture("madara_chapter_list.html")

      assert {:ok, chapters} = Madara.parse_chapter_list(html)

      numbers = Enum.map(chapters, & &1.chapter_number)
      assert numbers == Enum.sort(numbers)
    end
  end

  describe "parse_chapter_content/1" do
    test "paragraphs joined by double newline" do
      html = fixture("madara_chapter_content.html")

      assert {:ok, content} = Madara.parse_chapter_content(html)
      assert content =~ "The battle was fierce.\n\nRaon"
    end

    test "em tags converted to markdown italic" do
      html = fixture("madara_chapter_content.html")

      assert {:ok, content} = Madara.parse_chapter_content(html)
      assert content =~ "*unwavering*"
    end

    test "strong tags converted to markdown bold" do
      html = fixture("madara_chapter_content.html")

      assert {:ok, content} = Madara.parse_chapter_content(html)
      assert content =~ "**Heavenly Drive**"
    end

    test "angle bracket characters escaped to HTML entities" do
      html = fixture("madara_chapter_content.html")

      assert {:ok, content} = Madara.parse_chapter_content(html)
      assert content =~ "&lt;Gluttony&gt;"
    end

    test "empty/whitespace-only paragraphs omitted" do
      html = fixture("madara_chapter_content.html")

      assert {:ok, content} = Madara.parse_chapter_content(html)

      paragraphs = String.split(content, "\n\n")

      assert Enum.all?(paragraphs, fn p -> String.trim(p) != "" end),
             "Expected no blank paragraphs"
    end
  end

  describe "fetch_queue/0" do
    test "returns :madara_fetch" do
      assert Madara.fetch_queue() == :madara_fetch
    end
  end
end

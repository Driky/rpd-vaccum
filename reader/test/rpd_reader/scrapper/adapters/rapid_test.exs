defmodule RpdReader.Scrapper.Adapters.RapidTest do
  use ExUnit.Case, async: true

  alias RpdReader.Scrapper.Adapters.Rapid

  @fixtures_dir Path.expand("../../../support/fixtures/scrapper", __DIR__)

  defp fixture(name), do: File.read!(Path.join(@fixtures_dir, name))

  describe "parse_series_meta/1" do
    test "extracts title, synopsis, and cover_url from OG meta tags" do
      html = fixture("rapid_series_meta.html")

      assert {:ok, meta} = Rapid.parse_series_meta(html)
      assert meta.title == "The Beginning After The End"

      assert meta.synopsis =~
               "King Grey has unrivaled strength"

      assert meta.cover_url == "https://cdn.rapid.io/covers/tbate.jpg"
    end

    test "returns nil cover_url when og:image tag is absent" do
      html = fixture("rapid_series_meta_no_cover.html")

      assert {:ok, meta} = Rapid.parse_series_meta(html)
      assert meta.title == "No Cover Series"
      assert is_nil(meta.cover_url)
    end
  end

  describe "parse_chapter_list/1" do
    test "returns chapters sorted ascending by chapter_number" do
      json = fixture("rapid_chapter_list.json")

      assert {:ok, chapters} = Rapid.parse_chapter_list(json)

      numbers = Enum.map(chapters, & &1.chapter_number)
      assert numbers == Enum.sort(numbers)
    end

    test "filters out PREMIUM chapters" do
      json = fixture("rapid_chapter_list.json")

      assert {:ok, chapters} = Rapid.parse_chapter_list(json)

      assert Enum.all?(chapters, fn ch -> ch.access_type == "FREE" end),
             "Expected only FREE chapters, got: #{inspect(Enum.map(chapters, & &1.access_type))}"
    end

    test "each chapter has required fields" do
      json = fixture("rapid_chapter_list.json")

      assert {:ok, chapters} = Rapid.parse_chapter_list(json)

      for chapter <- chapters do
        assert is_integer(chapter.chapter_number)
        assert is_binary(chapter.title)
        assert is_binary(chapter.url)
        assert chapter.access_type == "FREE"
      end
    end
  end

  describe "parse_chapter_content/1" do
    test "paragraphs joined by double newline" do
      html = fixture("rapid_chapter_content.html")

      assert {:ok, content} = Rapid.parse_chapter_content(html)

      assert content =~
               "The world I woke up in was nothing like the one I had left.\n\nI was"
    end

    test "em tags converted to markdown italic" do
      html = fixture("rapid_chapter_content.html")

      assert {:ok, content} = Rapid.parse_chapter_content(html)
      assert content =~ "*confused*"
    end

    test "strong tags converted to markdown bold" do
      html = fixture("rapid_chapter_content.html")

      assert {:ok, content} = Rapid.parse_chapter_content(html)
      assert content =~ "**reincarnated**"
    end

    test "empty/whitespace-only paragraphs omitted" do
      html = fixture("rapid_chapter_content.html")

      assert {:ok, content} = Rapid.parse_chapter_content(html)

      paragraphs = String.split(content, "\n\n")

      assert Enum.all?(paragraphs, fn p -> String.trim(p) != "" end),
             "Expected no blank paragraphs, got: #{inspect(paragraphs)}"
    end
  end

  describe "parse_chapter_list/1 — HTML input" do
    test "returns {:ok, []} when input is HTML with allChaptersJson: '[]'" do
      html = ~S(<html><head></head><body>
        <script type="application/json" id="chapters-list-data">{"allChaptersJson":"[]","series":"test"}</script>
        </body></html>)

      assert {:ok, []} = Rapid.parse_chapter_list(html)
    end

    test "returns {:ok, chapters} when HTML island has non-empty allChaptersJson" do
      chapters_json =
        Jason.encode!([
          %{"chapterNumber" => 1, "title" => "Ch 1", "url" => "/ch-1", "accessType" => "FREE"},
          %{"chapterNumber" => 2, "title" => "Ch 2", "url" => "/ch-2", "accessType" => "PREMIUM"}
        ])

      html =
        ~s(<html><body><script type="application/json" id="chapters-list-data">{"allChaptersJson":#{Jason.encode!(chapters_json)}}</script></body></html>)

      assert {:ok, chapters} = Rapid.parse_chapter_list(html)
      assert length(chapters) == 1
      assert hd(chapters).chapter_number == 1
      assert hd(chapters).access_type == "FREE"
    end
  end

  describe "fetch_queue/0" do
    test "returns :rapid_fetch" do
      assert Rapid.fetch_queue() == :rapid_fetch
    end
  end
end

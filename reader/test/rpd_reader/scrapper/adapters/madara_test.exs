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

    test "prefers data-src over src for cover_url when both are present" do
      html = fixture("madara_series_meta_data_src.html")

      assert {:ok, meta} = Madara.parse_series_meta(html)

      assert meta.cover_url ==
               "https://webnoveltranslations.com/wp-content/uploads/2024/04/The-Reincarnated-Assassin-is-a-Genius-Swordsman-193x278.jpg"
    end

    test "extracts genres from .genres-content a elements" do
      html = fixture("madara_series_meta.html")

      assert {:ok, meta} = Madara.parse_series_meta(html)
      assert meta.genres == ["Action", "Fantasy", "Reincarnation"]
    end
  end

  describe "fetch_chapter_list/1" do
    test "sends exactly one POST to {series_url}ajax/chapters/ (not GET, no ?t=N)" do
      test_pid = self()
      call_count = :counters.new(1, [:atomics])

      plug = fn conn ->
        :counters.add(call_count, 1, 1)
        n = :counters.get(call_count, 1)
        send(test_pid, {:request, n, conn.method, conn.request_path, conn.query_string})
        Plug.Conn.send_resp(conn, 200, "<ul></ul>")
      end

      assert {:ok, _} =
               Madara.fetch_chapter_list("https://example.com/series/my-series/",
                 req_options: [plug: plug]
               )

      assert :counters.get(call_count, 1) == 1
      assert_received {:request, 1, "POST", "/series/my-series/ajax/chapters/", ""}
    end

    test "returns {:ok, html_body} on 200" do
      plug = fn conn ->
        Plug.Conn.send_resp(conn, 200, "<ul><li>chapter</li></ul>")
      end

      assert {:ok, body} =
               Madara.fetch_chapter_list("https://example.com/series/s/",
                 req_options: [plug: plug]
               )

      assert body =~ "chapter"
    end

    test "returns {:error, reason} on HTTP error" do
      plug = fn conn -> Plug.Conn.send_resp(conn, 403, "Forbidden") end

      assert {:error, _} =
               Madara.fetch_chapter_list("https://example.com/series/s/",
                 req_options: [plug: plug]
               )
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

defmodule RpdReader.PdfProcessor.HtmlAwareTest do
  use ExUnit.Case, async: true

  alias RpdReader.PdfProcessor.HtmlAware

  # TSV helper: build a minimal TSV with a header + word rows.
  # Each row: level page_num par_num block_num line_num word_num left top width height conf text
  # (12 columns — real pdftotext -tsv format, poppler 0.86+)
  # We use line_num to group words into lines. `top` and `height` drive paragraph detection.
  defp tsv_header,
    do:
      "level\tpage_num\tpar_num\tblock_num\tline_num\tword_num\tleft\ttop\twidth\theight\tconf\ttext"

  defp tsv_word(page, par, line, word, top, height, text) do
    "5\t#{page}\t#{par}\t0\t#{line}\t#{word}\t10\t#{top}\t50\t#{height}\t95\t#{text}"
  end

  defp build_tsv(rows) do
    ([tsv_header()] ++ rows) |> Enum.join("\n")
  end

  describe "process/1" do
    test "extracts title from first <b>...</b> text in HTML" do
      html = "<html><body>\n<b>Chapter One</b>\n<p>Body text here.</p>\n</body></html>"

      tsv =
        build_tsv([
          tsv_word(1, 1, 1, 1, 100, 14, "Body"),
          tsv_word(1, 1, 1, 2, 100, 14, "text"),
          tsv_word(1, 1, 1, 3, 100, 14, "here.")
        ])

      assert {:ok, %{title: "Chapter One"}} = HtmlAware.process(%{html: html, tsv: tsv})
    end

    test "converts <b>...</b> spans in body to **...**" do
      html = "<html><body>\n<b>Title</b>\n<b>bold word</b> normal text\n</body></html>"

      tsv =
        build_tsv([
          tsv_word(1, 1, 1, 1, 100, 14, "bold"),
          tsv_word(1, 1, 1, 2, 100, 14, "word"),
          tsv_word(1, 1, 1, 3, 100, 14, "normal"),
          tsv_word(1, 1, 1, 4, 100, 14, "text")
        ])

      assert {:ok, %{content: content}} = HtmlAware.process(%{html: html, tsv: tsv})
      assert content =~ "**bold word**"
    end

    test "converts <i>...</i> spans in body to *...*" do
      html = "<html><body>\n<b>Title</b>\n<i>italic text</i> normal\n</body></html>"

      tsv =
        build_tsv([
          tsv_word(1, 1, 1, 1, 100, 14, "italic"),
          tsv_word(1, 1, 1, 2, 100, 14, "text"),
          tsv_word(1, 1, 1, 3, 100, 14, "normal")
        ])

      assert {:ok, %{content: content}} = HtmlAware.process(%{html: html, tsv: tsv})
      assert content =~ "*italic text*"
    end

    test "inserts \\n\\n paragraph break when vertical gap > line_height" do
      # Line 1 at top=100, height=14 → y_bottom ≈ 114
      # Line 2 at top=150 → gap = 150 - 100 = 50 > 14 → paragraph break
      html = "<html><body>\n<b>Title</b>\nFirst line\nSecond line\n</body></html>"

      tsv =
        build_tsv([
          tsv_word(1, 1, 1, 1, 100, 14, "First"),
          tsv_word(1, 1, 1, 2, 100, 14, "line"),
          tsv_word(1, 1, 2, 3, 150, 14, "Second"),
          tsv_word(1, 1, 2, 4, 150, 14, "line")
        ])

      assert {:ok, %{content: content}} = HtmlAware.process(%{html: html, tsv: tsv})
      assert content =~ "First line\n\nSecond line"
    end

    test "joins consecutive lines with a space when gap <= line_height" do
      # Line 1 at top=100, height=14; Line 2 at top=115 → gap=15 > 14, so still a break.
      # Use gap=5 (top=105) to ensure no break.
      html = "<html><body>\n<b>Title</b>\nWord one Word two\n</body></html>"

      tsv =
        build_tsv([
          tsv_word(1, 1, 1, 1, 100, 14, "Word"),
          tsv_word(1, 1, 1, 2, 100, 14, "one"),
          tsv_word(1, 1, 2, 3, 105, 14, "Word"),
          tsv_word(1, 1, 2, 4, 105, 14, "two")
        ])

      assert {:ok, %{content: content}} = HtmlAware.process(%{html: html, tsv: tsv})
      assert content =~ "Word one Word two"
      refute content =~ "Word one\n\nWord two"
    end

    test "strips <hr/> tags" do
      html = "<html><body>\n<b>Title</b>\nSome text<hr/>More text\n</body></html>"

      tsv =
        build_tsv([
          tsv_word(1, 1, 1, 1, 100, 14, "Some"),
          tsv_word(1, 1, 1, 2, 100, 14, "text"),
          tsv_word(1, 1, 2, 3, 120, 14, "More"),
          tsv_word(1, 1, 2, 4, 120, 14, "text")
        ])

      assert {:ok, %{content: content}} = HtmlAware.process(%{html: html, tsv: tsv})
      refute content =~ "<hr"
      refute content =~ "hr/"
    end

    test "strips <a name=N> anchor tags" do
      html = "<html><body>\n<b>Title</b>\nText<a name=1></a>more\n</body></html>"

      tsv =
        build_tsv([tsv_word(1, 1, 1, 1, 100, 14, "Text"), tsv_word(1, 1, 1, 2, 100, 14, "more")])

      assert {:ok, %{content: content}} = HtmlAware.process(%{html: html, tsv: tsv})
      refute content =~ "<a"
      refute content =~ "name="
    end

    test "strips \\f (form feed) characters" do
      html = "<html><body>\n<b>Title</b>\nPage one\fPage two\n</body></html>"

      tsv =
        build_tsv([
          tsv_word(1, 1, 1, 1, 100, 14, "Page"),
          tsv_word(1, 1, 1, 2, 100, 14, "one"),
          tsv_word(1, 2, 2, 3, 100, 14, "Page"),
          tsv_word(1, 2, 2, 4, 100, 14, "two")
        ])

      assert {:ok, %{content: content}} = HtmlAware.process(%{html: html, tsv: tsv})
      refute content =~ "\f"
    end

    test "preserves • bullet characters" do
      # Use realistic tight spacing matching real pdftotext output: height=29.25,
      # gap=15 (115-100=15 ≤ 29.25) → lines joined with space by TSV detection,
      # then split_bullet_lines separates them into distinct paragraphs.
      html = "<html><body>\n<b>Title</b>\n• First item\n• Second item\n</body></html>"

      tsv =
        build_tsv([
          tsv_word(1, 1, 1, 1, 100, 29.25, "•"),
          tsv_word(1, 1, 1, 2, 100, 29.25, "First"),
          tsv_word(1, 1, 1, 3, 100, 29.25, "item"),
          tsv_word(1, 1, 2, 4, 115, 29.25, "•"),
          tsv_word(1, 1, 2, 5, 115, 29.25, "Second"),
          tsv_word(1, 1, 2, 6, 115, 29.25, "item")
        ])

      assert {:ok, %{content: content}} = HtmlAware.process(%{html: html, tsv: tsv})
      assert content =~ "• First item\n\n• Second item"
    end

    test "computes word_count on the final content" do
      html = "<html><body>\n<b>Title</b>\none two three four five\n</body></html>"

      tsv =
        build_tsv([
          tsv_word(1, 1, 1, 1, 100, 14, "one"),
          tsv_word(1, 1, 1, 2, 100, 14, "two"),
          tsv_word(1, 1, 1, 3, 100, 14, "three"),
          tsv_word(1, 1, 1, 4, 100, 14, "four"),
          tsv_word(1, 1, 1, 5, 100, 14, "five")
        ])

      assert {:ok, %{word_count: count}} = HtmlAware.process(%{html: html, tsv: tsv})
      assert count > 0
    end

    test "returns {:error, :blank_input} for empty HTML" do
      assert {:error, :blank_input} = HtmlAware.process(%{html: "", tsv: ""})
    end

    test "returns {:error, :blank_input} for missing HTML key" do
      assert {:error, :blank_input} = HtmlAware.process(%{tsv: "some tsv"})
    end

    test "returns {:error, :blank_input} for whitespace-only HTML" do
      assert {:error, :blank_input} = HtmlAware.process(%{html: "   \n  ", tsv: ""})
    end

    # ── Bug D: pdftohtml-realistic HTML (DOCTYPE + head/style + &#160; entities) ──

    # Simulates the raw HTML output of `pdftohtml -noframes -stdout`:
    # a full HTML document with DOCTYPE, a <head> block containing embedded <style>
    # CSS, and &#160; (non-breaking space) entities used as word separators.
    defp pdftohtml_doc do
      """
      <!DOCTYPE html>
      <html xmlns="http://www.w3.org/1999/xhtml">
      <head>
      <title></title>
      <meta http-equiv="Content-Type" content="text/html;charset=utf-8"/>
      <style type="text/css">
      <!--
      .c001{font-family:Verdana;font-size:12px;color:black}
      .c002{font-family:Georgia;font-size:14px;font-weight:bold}
      -->
      </style>
      </head>
      <body>
      <b>Chapter&#160;One</b>
      Hello&#160;world, this&#160;is a&#160;test.
      </body>
      </html>
      """
    end

    test "title has no &#160; entities (decoded to space)" do
      tsv =
        build_tsv([
          tsv_word(1, 1, 1, 1, 100, 14, "Hello"),
          tsv_word(1, 1, 1, 2, 100, 14, "world,")
        ])

      assert {:ok, %{title: title}} = HtmlAware.process(%{html: pdftohtml_doc(), tsv: tsv})
      refute title =~ "&#160;"
      assert title == "Chapter One"
    end

    test "content contains no CSS fragments when TSV is absent (no-TSV fallback path)" do
      assert {:ok, %{content: content}} = HtmlAware.process(%{html: pdftohtml_doc(), tsv: ""})
      refute content =~ "Verdana"
      refute content =~ "c001"
      refute content =~ "font-family"
    end

    test "content contains no DOCTYPE text when TSV is absent" do
      assert {:ok, %{content: content}} = HtmlAware.process(%{html: pdftohtml_doc(), tsv: ""})
      refute content =~ "DOCTYPE"
    end

    test "&#160;-joined words in a bold span receive bold formatting when matched by TSV" do
      # pdftohtml uses &#160; between words inside <b> spans.
      # After decoding, the chunk words must match the TSV words so bold is applied.
      html = """
      <!DOCTYPE html>
      <html>
      <head>
      <style type="text/css">.c001{font-family:Verdana}</style>
      </head>
      <body>
      <b>Title</b>
      Normal and <b>bold&#160;text</b> here.
      </body>
      </html>
      """

      tsv =
        build_tsv([
          tsv_word(1, 1, 1, 1, 100, 14, "Normal"),
          tsv_word(1, 1, 1, 2, 100, 14, "and"),
          tsv_word(1, 1, 1, 3, 100, 14, "bold"),
          tsv_word(1, 1, 1, 4, 100, 14, "text"),
          tsv_word(1, 1, 1, 5, 100, 14, "here.")
        ])

      assert {:ok, %{content: content}} = HtmlAware.process(%{html: html, tsv: tsv})
      assert content =~ "**bold text**"
    end

    test "title is excluded from content" do
      html = "<html><body>\n<b>Chapter Two</b>\nBody of the chapter.\n</body></html>"

      tsv =
        build_tsv([
          tsv_word(1, 1, 1, 1, 100, 14, "Body"),
          tsv_word(1, 1, 1, 2, 100, 14, "of"),
          tsv_word(1, 1, 1, 3, 100, 14, "the"),
          tsv_word(1, 1, 1, 4, 100, 14, "chapter.")
        ])

      assert {:ok, %{title: title, content: content}} = HtmlAware.process(%{html: html, tsv: tsv})
      assert title == "Chapter Two"
      refute content =~ "Chapter Two"
    end

    # ── Bug F: notification block structure ──

    test "split_bullet_lines: notification block header + bullets in tight TSV spacing" do
      # Bold header followed by bullet items, all with tight line spacing (gap ≤ height).
      # Without split_bullet_lines they'd be space-joined; with it bullets get separated.
      html = "<html><body>\n<b>Title</b>\n<b>Header</b>\n• item1\n• item2\n</body></html>"

      tsv =
        build_tsv([
          tsv_word(1, 1, 1, 1, 100, 29.25, "Header"),
          tsv_word(1, 1, 2, 1, 115, 29.25, "•"),
          tsv_word(1, 1, 2, 2, 115, 29.25, "item1"),
          tsv_word(1, 1, 3, 1, 130, 29.25, "•"),
          tsv_word(1, 1, 3, 2, 130, 29.25, "item2")
        ])

      assert {:ok, %{content: content}} = HtmlAware.process(%{html: html, tsv: tsv})
      assert content =~ "**Header**\n\n• item1"
      assert content =~ "item1\n\n• item2"
    end

    test "split_bullet_lines: handles leading • with no preceding space" do
      # When body starts directly with a bullet (no space before •),
      # split_bullet_lines must still produce the correct paragraph break.
      html = "<html><body>\n<b>Title</b>\n• item1\n• item2\n</body></html>"

      tsv =
        build_tsv([
          tsv_word(1, 1, 1, 1, 100, 29.25, "•"),
          tsv_word(1, 1, 1, 2, 100, 29.25, "item1"),
          tsv_word(1, 1, 2, 1, 115, 29.25, "•"),
          tsv_word(1, 1, 2, 2, 115, 29.25, "item2")
        ])

      assert {:ok, %{content: content}} = HtmlAware.process(%{html: html, tsv: tsv})
      assert String.starts_with?(content, "• item1")
      assert content =~ "item1\n\n• item2"
    end

    # ── Bug F Phase 2: italic notification intro before bold header ──

    test "split_italic_notification_headers: italic ending in ? before bold is split by \\n\\n" do
      # <i>voice line?</i> followed by <b>Header</b> in tight TSV spacing
      # → split_italic_notification_headers inserts \n\n between them
      html = "<html><body>\n<b>Title</b>\n<i>voice line?</i>\n<b>Header</b>\n</body></html>"

      tsv =
        build_tsv([
          tsv_word(1, 1, 1, 1, 100, 29.25, "voice"),
          tsv_word(1, 1, 1, 2, 100, 29.25, "line?"),
          tsv_word(1, 1, 2, 1, 115, 29.25, "Header")
        ])

      assert {:ok, %{content: content}} = HtmlAware.process(%{html: html, tsv: tsv})
      assert content =~ "*voice line?*\n\n**Header**"
    end

    test "split_italic_notification_headers: italic NOT ending in terminal punct stays joined to bold" do
      # Italic spans not ending in ? ! . are NOT split from a following bold span.
      html = "<html><body>\n<b>Title</b>\n<i>some thought</i>\n<b>Header</b>\n</body></html>"

      tsv =
        build_tsv([
          tsv_word(1, 1, 1, 1, 100, 29.25, "some"),
          tsv_word(1, 1, 1, 2, 100, 29.25, "thought"),
          tsv_word(1, 1, 2, 1, 115, 29.25, "Header")
        ])

      assert {:ok, %{content: content}} = HtmlAware.process(%{html: html, tsv: tsv})
      refute content =~ "*some thought*\n\n**Header**"
      assert content =~ "*some thought* **Header**"
    end

    # ── Bug E: TSV 12-col fix + <br/> strip + full entity decode ──

    test "paragraph detection works with 12-column float-coordinate TSV" do
      # Real pdftotext -tsv output (poppler 0.86+) has 12 columns:
      # level page_num par_num block_num line_num word_num left top width height conf text
      # with floating-point top/height values.
      html = "<html><body>\n<b>Title</b>\nFirst line\nSecond line\n</body></html>"

      tsv =
        [
          "level\tpage_num\tpar_num\tblock_num\tline_num\tword_num\tleft\ttop\twidth\theight\tconf\ttext",
          "5\t1\t1\t0\t1\t1\t10\t100.5\t50\t14.2\t95\tFirst",
          "5\t1\t1\t0\t1\t2\t60\t100.5\t50\t14.2\t95\tline",
          "5\t1\t1\t0\t2\t1\t10\t150.0\t50\t14.2\t95\tSecond",
          "5\t1\t1\t0\t2\t2\t60\t150.0\t50\t14.2\t95\tline"
        ]
        |> Enum.join("\n")

      assert {:ok, %{content: content}} = HtmlAware.process(%{html: html, tsv: tsv})
      assert content =~ "First line\n\nSecond line"
    end

    test "strips <br/> tags so they do not appear in formatted content" do
      # pdftohtml may emit <br/> inside <b> spans; stripping them before parsing
      # prevents raw HTML tags leaking into the chapter content.
      html = "<html><body>\n<b>Title</b>\n<b>bold <br/> text</b>.\n</body></html>"

      assert {:ok, %{content: content}} = HtmlAware.process(%{html: html, tsv: ""})
      refute content =~ "<br"
    end

    test "&#34;-prefixed bold span receives ** formatting when matched by corrected TSV" do
      # pdftohtml encodes double-quotes as &#34; — after general numeric entity decode,
      # the span content matches the TSV words and bold formatting is applied.
      html =
        "<html><body>\n<b>Title</b>\n<b>&#34;Hello world&#34;</b> said.\n</body></html>"

      tsv =
        build_tsv([
          tsv_word(1, 1, 1, 1, 100, 14, ~s("Hello)),
          tsv_word(1, 1, 1, 2, 100, 14, ~s(world")),
          tsv_word(1, 1, 1, 3, 100, 14, "said.")
        ])

      assert {:ok, %{content: content}} = HtmlAware.process(%{html: html, tsv: tsv})
      assert content =~ ~s(**"Hello world"**)
    end

    # ── Plain-text title fallback (no <b> tag) ──

    test "extracts title from first plain-text line when no <b> tag is present" do
      html = "<html><body>\nChapter 54 (2,545 words)\nBody text here.\n</body></html>"

      tsv =
        build_tsv([
          tsv_word(1, 1, 1, 1, 100, 14, "Body"),
          tsv_word(1, 1, 1, 2, 100, 14, "text"),
          tsv_word(1, 1, 1, 3, 100, 14, "here.")
        ])

      assert {:ok, %{title: "Chapter 54 (2,545 words)"}} =
               HtmlAware.process(%{html: html, tsv: tsv})
    end

    test "plain-text title is excluded from content when no <b> tag is present" do
      html = "<html><body>\nChapter 54 (2,545 words)\nBody text here.\n</body></html>"

      tsv =
        build_tsv([
          tsv_word(1, 1, 1, 1, 100, 14, "Body"),
          tsv_word(1, 1, 1, 2, 100, 14, "text"),
          tsv_word(1, 1, 1, 3, 100, 14, "here.")
        ])

      assert {:ok, %{title: title, content: content}} = HtmlAware.process(%{html: html, tsv: tsv})
      assert title == "Chapter 54 (2,545 words)"
      refute content =~ "Chapter 54"
    end

    # ── Bug F integration: fixture-based test for chapter 34 ──

    test "fixture: chapter_34 produces correct title, content structure, and word count" do
      # End-to-end test using real pdftohtml + pdftotext -tsv output for chapter 34.
      # Verifies: entity decoding, notification block bullet splits (Bug F Phase 1),
      # and italic→bold header splits (Bug F Phase 2).
      html = File.read!("test/fixtures/chapter_34_pdftohtml.html")
      tsv = File.read!("test/fixtures/chapter_34_pdftotext.tsv")

      assert {:ok, result} = HtmlAware.process(%{html: html, tsv: tsv})

      # Title includes the parenthetical word count from the chapter heading
      assert result.title == "Chapter 34 (2,143 words)"

      # Notification block: bold header immediately followed by tight-spaced bullets
      assert result.content =~ "**Realm Matriarch**\n\n• [Adept]"

      # Italic intro line before notification header is split by paragraph break
      assert result.content =~ "*Why aren't you listening to me?*\n\n**Realm Matriarch**"

      # No undecoded numeric entities remain in content
      refute result.content =~ "&#"

      # Word count is in the expected range for this chapter (~2143 words)
      assert result.word_count in 2000..2300
    end
  end
end

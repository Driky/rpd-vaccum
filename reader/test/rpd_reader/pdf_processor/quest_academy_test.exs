defmodule RpdReader.PdfProcessor.QuestAcademyTest do
  use ExUnit.Case, async: true

  alias RpdReader.PdfProcessor.QuestAcademy

  describe "process/1" do
    test "returns {:error, :blank_input} for empty HTML" do
      assert {:error, :blank_input} = QuestAcademy.process(%{html: "", tsv: ""})
    end

    test "returns {:error, :blank_input} for whitespace-only HTML" do
      assert {:error, :blank_input} = QuestAcademy.process(%{html: "   \n  ", tsv: ""})
    end

    test "returns {:error, :blank_input} for non-map input (plain string)" do
      assert {:error, :blank_input} = QuestAcademy.process("<html>some content</html>")
    end

    test "returns {:error, :blank_input} for non-map input (nil)" do
      assert {:error, :blank_input} = QuestAcademy.process(nil)
    end

    # ── Old format: title in <b> tag ──

    test "extracts title from first <b>...</b> tag (old format)" do
      html = "<html><body><b>Chapter 30 (2,554 words)<br/></b>\nBody text here.\n</body></html>"

      assert {:ok, %{title: "Chapter 30 (2,554 words)"}} =
               QuestAcademy.process(%{html: html, tsv: ""})
    end

    test "body does not contain title when title is in bold tag" do
      html = "<html><body><b>Chapter 30 (2,554 words)<br/></b>\nBody text here.\n</body></html>"

      assert {:ok, %{title: title, content: content}} =
               QuestAcademy.process(%{html: html, tsv: ""})

      assert title == "Chapter 30 (2,554 words)"
      refute content =~ "Chapter 30"
    end

    test "title with &#160; non-breaking spaces decoded (old format)" do
      html =
        "<html><body><b>Chapter&#160;40&#160;(2,132&#160;words)<br/></b>\nBody.\n</body></html>"

      assert {:ok, %{title: "Chapter 40 (2,132 words)"}} =
               QuestAcademy.process(%{html: html, tsv: ""})
    end

    # ── New format: plain-text title (no <b> tag) ──

    test "extracts title from first plain-text line when no <b> tag (new format)" do
      html =
        "<a name=1></a>Chapter 61 (2,167 words)<br/>First paragraph line one<br/>\nline two<br/>"

      assert {:ok, %{title: "Chapter 61 (2,167 words)"}} =
               QuestAcademy.process(%{html: html, tsv: ""})
    end

    test "plain-text title does not include body content (new format)" do
      html =
        "<a name=1></a>Chapter 61 (2,167 words)<br/>First paragraph line one<br/>\nline two<br/>"

      assert {:ok, %{title: title, content: content}} =
               QuestAcademy.process(%{html: html, tsv: ""})

      assert title == "Chapter 61 (2,167 words)"
      refute content =~ "Chapter 61"
    end

    # ── Body content formatting ──

    test "converts <i>...</i> to *...*" do
      html =
        "<html><body><b>Title</b><br/>\n<i>You don't need to do this.</i><br/>\n</body></html>"

      assert {:ok, %{content: content}} = QuestAcademy.process(%{html: html, tsv: ""})
      assert content =~ "*You don't need to do this.*"
    end

    test "converts <b>...</b> spans in body to **...**" do
      html = "<html><body><b>Title</b><br/>\n<b>Jackal (Drone)</b> text<br/>\n</body></html>"
      assert {:ok, %{content: content}} = QuestAcademy.process(%{html: html, tsv: ""})
      assert content =~ "**Jackal (Drone)**"
    end

    test "separates paragraphs that are on different HTML lines" do
      # pdftohtml 0.36: each HTML line = one paragraph; <br/>\n at end of line = paragraph break
      html =
        "<html><body><b>Title</b><br/>\n" <>
          "First paragraph line.<br/>\n" <>
          "Second paragraph.<br/>\n" <>
          "</body></html>"

      assert {:ok, %{content: content}} = QuestAcademy.process(%{html: html, tsv: ""})
      assert content =~ "First paragraph line.\n\nSecond paragraph."
    end

    test "joins soft-wrapped lines within a paragraph with a space" do
      # pdftohtml 0.36: soft-wraps within a paragraph are <br/> NOT followed by \n
      html =
        "<html><body><b>Title</b><br/>\n" <>
          "Line one<br/>Line two<br/>\n" <>
          "</body></html>"

      assert {:ok, %{content: content}} = QuestAcademy.process(%{html: html, tsv: ""})
      assert content =~ "Line one Line two"
      refute content =~ "Line one\n\nLine two"
    end

    test "real pdftohtml 0.36 structure: multi-br within line = one paragraph, each line = separate paragraph" do
      # Real structure from pdftohtml 0.36 for Quest Academy chapters:
      # <title><br/>para1word1<br/>para1word2<br/>\npara2word1<br/>para2word2<br/>\n
      html =
        "Chapter 61 (2,167 words)<br/>" <>
          "Maybe it was because of how close it was to graduation, but the stands were practically filled with third-<br/>" <>
          "year students. Seeing two Saviours fighting<br/>" <>
          "each other would definitely highlight their strengths and weaknesses.<br/>\n" <>
          "Maxine stood at the centre of the amphitheatre stage.<br/>\n"

      assert {:ok, %{title: title, content: content}} =
               QuestAcademy.process(%{html: html, tsv: ""})

      assert title == "Chapter 61 (2,167 words)"

      # First paragraph: all soft-wrapped lines joined with space
      assert content =~
               "Maybe it was because of how close it was to graduation, but the stands were practically filled with third- year students. Seeing two Saviours fighting each other would definitely highlight their strengths and weaknesses."

      # Second paragraph is separate
      assert content =~ "Maxine stood at the centre of the amphitheatre stage."

      # They are separated by a paragraph break, not merged
      assert content =~
               "weaknesses.\n\nMaxine stood"
    end

    test "strips <a name=N> anchor tags" do
      html = "<html><body><b>Title</b><br/>\n<a name=2></a>Body text.<br/>\n</body></html>"
      assert {:ok, %{content: content}} = QuestAcademy.process(%{html: html, tsv: ""})
      refute content =~ "<a"
      refute content =~ "name="
    end

    test "strips <hr/> tags" do
      html = "<html><body><b>Title</b><br/>\nBefore<hr/>After<br/>\n</body></html>"
      assert {:ok, %{content: content}} = QuestAcademy.process(%{html: html, tsv: ""})
      refute content =~ "<hr"
    end

    # ── Word count ──

    test "word_count excludes asterisk markers" do
      html =
        "<html><body><b>Title</b><br/>\n<i>italic text</i> <b>bold text</b><br/>\n</body></html>"

      assert {:ok, %{content: content, word_count: word_count}} =
               QuestAcademy.process(%{html: html, tsv: ""})

      clean_words =
        content |> String.replace(~r/\*+/, "") |> String.split(~r/\s+/, trim: true) |> length()

      assert word_count == clean_words
    end
  end
end

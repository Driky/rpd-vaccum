defmodule RpdReader.PdfProcessor.StandardTest do
  use ExUnit.Case, async: true

  alias RpdReader.PdfProcessor.Standard

  describe "process/1" do
    test "extracts title from the first non-blank line" do
      text = "Chapter One\n\nThis is the body text.\n"

      assert {:ok, %{title: "Chapter One"}} = Standard.process(text)
    end

    test "returns the remaining body as content" do
      text = "Chapter One\n\nThis is the body text.\n"

      assert {:ok, %{content: content}} = Standard.process(text)
      assert content =~ "body text"
      refute content =~ "Chapter One"
    end

    test "strips lone-number lines (page numbers)" do
      text = "Chapter Two\n\nSome content here.\n\n42\n\nMore content.\n"

      assert {:ok, %{content: content}} = Standard.process(text)
      refute content =~ ~r/^42$/m
      assert content =~ "Some content here."
      assert content =~ "More content."
    end

    test "strips 'N,NNN words' lines" do
      text = "Chapter Three\n\nBody content.\n\n1,234 words\n\nMore body.\n"

      assert {:ok, %{content: content}} = Standard.process(text)
      refute content =~ "1,234 words"
      assert content =~ "Body content."
    end

    test "strips 'N words' lines (single word count)" do
      text = "Chapter Four\n\nBody.\n\n500 words\n\nMore.\n"

      assert {:ok, %{content: content}} = Standard.process(text)
      refute content =~ "500 words"
    end

    test "returns correct word_count" do
      text = "Title\n\none two three four five\n"

      assert {:ok, %{word_count: count}} = Standard.process(text)
      assert count > 0
    end

    test "returns {:error, _} for blank input" do
      assert {:error, _} = Standard.process("")
      assert {:error, _} = Standard.process("   \n  \n")
    end

    test "skips leading blank lines to find title" do
      text = "\n\nActual Title\n\nBody content.\n"

      assert {:ok, %{title: "Actual Title"}} = Standard.process(text)
    end

    test "preserves blank lines in body as paragraph separators" do
      text = "Chapter Title\n\nFirst paragraph.\n\nSecond paragraph.\n"

      assert {:ok, %{content: content}} = Standard.process(text)
      assert content =~ "First paragraph.\n\nSecond paragraph."
    end

    test "page number lines stripped but surrounding blank lines preserved" do
      text = "Chapter Title\n\nFirst paragraph.\n\n42\n\nSecond paragraph.\n"

      assert {:ok, %{content: content}} = Standard.process(text)
      refute content =~ ~r/^42$/m
      assert content =~ "First paragraph."
      assert content =~ "Second paragraph."
    end

    test "word count lines stripped and blank lines preserved around them" do
      text = "Chapter Title\n\nBody content.\n\n1,234 words\n\nMore body.\n"

      assert {:ok, %{content: content}} = Standard.process(text)
      refute content =~ "1,234 words"
      assert content =~ "Body content."
      assert content =~ "More body."
    end
  end
end

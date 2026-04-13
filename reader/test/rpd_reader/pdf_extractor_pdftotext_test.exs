defmodule RpdReader.PdfExtractor.PdftotextTest do
  use ExUnit.Case, async: false

  alias RpdReader.PdfExtractor.Pdftotext

  @env_key :__pdftotext_cmd_runner__

  setup do
    original = Application.get_env(:rpd_reader, @env_key)

    on_exit(fn ->
      if original == nil do
        Application.delete_env(:rpd_reader, @env_key)
      else
        Application.put_env(:rpd_reader, @env_key, original)
      end
    end)

    :ok
  end

  describe "extract/1" do
    test "calls pdftotext with [path, \"-\"] and returns {:ok, text} on exit 0" do
      test_pid = self()

      Application.put_env(:rpd_reader, @env_key, fn cmd, args ->
        send(test_pid, {:cmd, cmd, args})
        {"Chapter One\n\nParagraph text.\n", 0}
      end)

      assert {:ok, text} = Pdftotext.extract("/path/to/file.pdf")
      assert text == "Chapter One\n\nParagraph text.\n"
      assert_received {:cmd, "pdftotext", ["/path/to/file.pdf", "-"]}
    end

    test "returns {:ok, text} when pdftotext exits 0" do
      Application.put_env(:rpd_reader, @env_key, fn _cmd, _args ->
        {"extracted text content", 0}
      end)

      assert {:ok, "extracted text content"} = Pdftotext.extract("/some/file.pdf")
    end

    test "returns {:error, output} when pdftotext exits with non-zero code" do
      Application.put_env(:rpd_reader, @env_key, fn _cmd, _args ->
        {"Error: cannot open file\n", 1}
      end)

      assert {:error, "Error: cannot open file\n"} = Pdftotext.extract("/missing/file.pdf")
    end

    test "uses cmd runner hook from Application env" do
      test_pid = self()

      Application.put_env(:rpd_reader, @env_key, fn cmd, args ->
        send(test_pid, {:called_with, cmd, args})
        {"text", 0}
      end)

      Pdftotext.extract("/hook/test.pdf")
      assert_received {:called_with, "pdftotext", ["/hook/test.pdf", "-"]}
    end
  end
end

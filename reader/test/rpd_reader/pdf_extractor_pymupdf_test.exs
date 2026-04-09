defmodule RpdReader.PdfExtractor.PymupdfTest do
  use ExUnit.Case, async: false

  alias RpdReader.PdfExtractor.Pymupdf

  @env_key :__pymupdf_cmd_runner__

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
    test "success path: returns {:ok, text} when scrapper exits 0" do
      Application.put_env(:rpd_reader, @env_key, fn _cmd, _args ->
        {"*Chapter One*\n\nParagraph text.\n", 0}
      end)

      assert {:ok, text} = Pymupdf.extract("/path/to/file.pdf")
      assert text =~ "Chapter One"
    end

    test "non-zero exit returns {:error, _}" do
      Application.put_env(:rpd_reader, @env_key, fn _cmd, _args ->
        {"Error: cannot open file", 1}
      end)

      assert {:error, _} = Pymupdf.extract("/path/to/broken.pdf")
    end

    test "executable not found returns {:error, _}" do
      Application.put_env(:rpd_reader, @env_key, fn _cmd, _args ->
        raise ErlangError, original: :enoent
      end)

      assert {:error, _} = Pymupdf.extract("/path/to/file.pdf")
    end
  end
end

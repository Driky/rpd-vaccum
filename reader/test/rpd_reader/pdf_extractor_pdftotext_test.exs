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
    test "success path: returns {:ok, text} when pdftotext exits 0" do
      Application.put_env(:rpd_reader, @env_key, fn "pdftotext", _args ->
        {"Extracted text content\n", 0}
      end)

      assert {:ok, "Extracted text content\n"} = Pdftotext.extract("/path/to/file.pdf")
    end

    test "non-zero exit returns {:error, _}" do
      Application.put_env(:rpd_reader, @env_key, fn "pdftotext", _args ->
        {"Error: cannot open file", 1}
      end)

      assert {:error, _} = Pdftotext.extract("/path/to/broken.pdf")
    end

    test "missing file (nonexistent path) returns {:error, _}" do
      Application.put_env(:rpd_reader, @env_key, fn "pdftotext", ["-layout", path, "-"] ->
        if File.exists?(path) do
          {"some text", 0}
        else
          {"Error: no such file", 2}
        end
      end)

      assert {:error, _} = Pdftotext.extract("/nonexistent/file.pdf")
    end
  end
end

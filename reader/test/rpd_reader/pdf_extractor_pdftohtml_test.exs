defmodule RpdReader.PdfExtractor.PdftohtmlTest do
  use ExUnit.Case, async: false

  alias RpdReader.PdfExtractor.Pdftohtml

  @html_key :__pdf_html_cmd_runner__
  @tsv_key :__pdf_tsv_cmd_runner__

  setup do
    orig_html = Application.get_env(:rpd_reader, @html_key)
    orig_tsv = Application.get_env(:rpd_reader, @tsv_key)

    on_exit(fn ->
      if orig_html == nil do
        Application.delete_env(:rpd_reader, @html_key)
      else
        Application.put_env(:rpd_reader, @html_key, orig_html)
      end

      if orig_tsv == nil do
        Application.delete_env(:rpd_reader, @tsv_key)
      else
        Application.put_env(:rpd_reader, @tsv_key, orig_tsv)
      end
    end)

    :ok
  end

  describe "extract/1" do
    test "calls pdftohtml -noframes -stdout path and pdftotext -tsv path -" do
      test_pid = self()

      Application.put_env(:rpd_reader, @html_key, fn cmd, args ->
        send(test_pid, {:html_cmd, cmd, args})
        {"<html><body>text</body></html>", 0}
      end)

      Application.put_env(:rpd_reader, @tsv_key, fn cmd, args ->
        send(test_pid, {:tsv_cmd, cmd, args})
        {"word\tx\ty\tw\th\tblock\tpar\tline\tconf\n", 0}
      end)

      assert {:ok, _} = Pdftohtml.extract("/path/to/file.pdf")
      assert_received {:html_cmd, "pdftohtml", ["-noframes", "-stdout", "/path/to/file.pdf"]}
      assert_received {:tsv_cmd, "pdftotext", ["-tsv", "/path/to/file.pdf", "-"]}
    end

    test "returns {:ok, %{html: html, tsv: tsv}} when both commands succeed" do
      html = "<html><body><b>Chapter 1</b><p>Some text here.</p></body></html>"
      tsv = "level\tpage_num\tpar_num\tline_num\tword_num\tleft\ttop\twidth\theight\tconf\ttext\n"

      Application.put_env(:rpd_reader, @html_key, fn _cmd, _args -> {html, 0} end)
      Application.put_env(:rpd_reader, @tsv_key, fn _cmd, _args -> {tsv, 0} end)

      assert {:ok, %{html: ^html, tsv: ^tsv}} = Pdftohtml.extract("/path/to/file.pdf")
    end

    test "returns {:error, reason} when pdftohtml exits non-zero" do
      Application.put_env(:rpd_reader, @html_key, fn _cmd, _args ->
        {"Error: cannot open file\n", 1}
      end)

      Application.put_env(:rpd_reader, @tsv_key, fn _cmd, _args ->
        {"tsv output", 0}
      end)

      assert {:error, _reason} = Pdftohtml.extract("/missing/file.pdf")
    end

    test "returns {:error, reason} when pdftotext -tsv exits non-zero" do
      Application.put_env(:rpd_reader, @html_key, fn _cmd, _args ->
        {"<html><body>text</body></html>", 0}
      end)

      Application.put_env(:rpd_reader, @tsv_key, fn _cmd, _args ->
        {"Error: tsv failed\n", 1}
      end)

      assert {:error, _reason} = Pdftohtml.extract("/path/to/file.pdf")
    end

    test "uses __pdf_html_cmd_runner__ hook from Application env" do
      test_pid = self()

      Application.put_env(:rpd_reader, @html_key, fn cmd, args ->
        send(test_pid, {:html_hook_called, cmd, args})
        {"html output", 0}
      end)

      Application.put_env(:rpd_reader, @tsv_key, fn _cmd, _args -> {"tsv output", 0} end)

      Pdftohtml.extract("/hook/test.pdf")
      assert_received {:html_hook_called, "pdftohtml", ["-noframes", "-stdout", "/hook/test.pdf"]}
    end

    test "uses __pdf_tsv_cmd_runner__ hook from Application env" do
      test_pid = self()

      Application.put_env(:rpd_reader, @html_key, fn _cmd, _args -> {"html output", 0} end)

      Application.put_env(:rpd_reader, @tsv_key, fn cmd, args ->
        send(test_pid, {:tsv_hook_called, cmd, args})
        {"tsv output", 0}
      end)

      Pdftohtml.extract("/hook/test.pdf")
      assert_received {:tsv_hook_called, "pdftotext", ["-tsv", "/hook/test.pdf", "-"]}
    end
  end
end

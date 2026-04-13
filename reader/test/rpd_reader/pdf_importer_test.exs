defmodule RpdReader.PdfImporterTest do
  use ExUnit.Case, async: false

  alias RpdReader.Catalog.Series
  alias RpdReader.PdfImporter

  @html_key :__pdf_html_cmd_runner__
  @tsv_key :__pdf_tsv_cmd_runner__

  defp mock_extraction(title, body, exit_code \\ 0) do
    html = "<html><body><b>#{title}</b>#{body}</body></html>"
    tsv = build_mock_tsv(body)
    Application.put_env(:rpd_reader, @html_key, fn _cmd, _args -> {html, exit_code} end)
    Application.put_env(:rpd_reader, @tsv_key, fn _cmd, _args -> {tsv, 0} end)
  end

  defp mock_extraction_failure do
    Application.put_env(:rpd_reader, @html_key, fn _cmd, _args -> {"error\n", 1} end)
    Application.put_env(:rpd_reader, @tsv_key, fn _cmd, _args -> {"", 0} end)
  end

  defp build_mock_tsv(body) do
    header = "level\tpage_num\tpar_num\tline_num\tword_num\tleft\ttop\twidth\theight\tconf\ttext"

    rows =
      body
      |> String.split(~r/\s+/, trim: true)
      |> Enum.with_index(1)
      |> Enum.map(fn {w, i} -> "5\t1\t1\t1\t#{i}\t10\t100\t50\t14\t95\t#{w}" end)

    ([header] ++ rows) |> Enum.join("\n")
  end

  setup do
    orig_html = Application.get_env(:rpd_reader, @html_key)
    orig_tsv = Application.get_env(:rpd_reader, @tsv_key)

    on_exit(fn ->
      if orig_html == nil,
        do: Application.delete_env(:rpd_reader, @html_key),
        else: Application.put_env(:rpd_reader, @html_key, orig_html)

      if orig_tsv == nil,
        do: Application.delete_env(:rpd_reader, @tsv_key),
        else: Application.put_env(:rpd_reader, @tsv_key, orig_tsv)
    end)

    :ok
  end

  defp flat_series do
    %Series{
      id: 1,
      slug: "test",
      title: "Test",
      format: "flat",
      source: "scraped",
      pdf_processor: nil
    }
  end

  describe "import/2" do
    test "success path returns chapter attrs" do
      mock_extraction("Chapter Title", "Body content here.")

      assert {:ok, attrs} = PdfImporter.import(flat_series(), "/fake/path.pdf")

      assert attrs.title == "Chapter Title"
      assert attrs.content =~ "Body content"
      assert is_binary(attrs.content_html)
      assert attrs.content_html =~ "Body content"
      assert attrs.word_count > 0
      assert attrs.source == "pdf"
    end

    test "respects per-series pdf_processor override" do
      # Use a custom processor module that returns a known result regardless of input.
      defmodule TestProcessor do
        @behaviour RpdReader.PdfProcessor
        @impl RpdReader.PdfProcessor
        def process(_data) do
          {:ok, %{title: "Custom Title", content: "Custom content.", word_count: 2}}
        end
      end

      series_with_override = %Series{
        id: 2,
        slug: "override",
        title: "Override",
        format: "flat",
        source: "scraped",
        pdf_processor: inspect(TestProcessor)
      }

      mock_extraction("Any Title", "raw text")

      assert {:ok, attrs} = PdfImporter.import(series_with_override, "/fake/path.pdf")
      assert attrs.title == "Custom Title"
    end

    test "propagates extractor errors" do
      mock_extraction_failure()

      assert {:error, _} = PdfImporter.import(flat_series(), "/fake/path.pdf")
    end

    test "propagates processor errors" do
      # blank HTML → HtmlAware returns {:error, :blank_input}
      Application.put_env(:rpd_reader, @html_key, fn _cmd, _args -> {"   ", 0} end)
      Application.put_env(:rpd_reader, @tsv_key, fn _cmd, _args -> {"", 0} end)

      assert {:error, _} = PdfImporter.import(flat_series(), "/fake/path.pdf")
    end
  end
end

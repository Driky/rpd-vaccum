defmodule RpdReader.PdfImporterTest do
  use ExUnit.Case, async: false

  alias RpdReader.Catalog.Series
  alias RpdReader.PdfImporter

  @extractor_key :__pdftotext_cmd_runner__

  defp mock_extractor(text, exit_code \\ 0) do
    Application.put_env(:rpd_reader, @extractor_key, fn "pdftotext", _args ->
      {text, exit_code}
    end)
  end

  setup do
    original_extractor = Application.get_env(:rpd_reader, @extractor_key)

    on_exit(fn ->
      if original_extractor == nil do
        Application.delete_env(:rpd_reader, @extractor_key)
      else
        Application.put_env(:rpd_reader, @extractor_key, original_extractor)
      end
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
      mock_extractor("Chapter Title\n\nBody content here.\n")

      assert {:ok, attrs} = PdfImporter.import(flat_series(), "/fake/path.pdf")

      assert attrs.title == "Chapter Title"
      assert attrs.content =~ "Body content"
      assert is_binary(attrs.content_html)
      assert attrs.content_html =~ "Body content"
      assert attrs.word_count > 0
      assert attrs.source == "pdf"
    end

    test "respects per-series pdf_processor override" do
      # Use a custom processor module that returns a known result
      defmodule TestProcessor do
        @behaviour RpdReader.PdfProcessor
        @impl RpdReader.PdfProcessor
        def process(_text) do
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

      mock_extractor("Any raw text\n")

      assert {:ok, attrs} = PdfImporter.import(series_with_override, "/fake/path.pdf")
      assert attrs.title == "Custom Title"
    end

    test "propagates extractor errors" do
      mock_extractor("error output", 1)

      assert {:error, _} = PdfImporter.import(flat_series(), "/fake/path.pdf")
    end

    test "propagates processor errors" do
      # blank text → Standard returns {:error, :blank_input}
      mock_extractor("")

      assert {:error, _} = PdfImporter.import(flat_series(), "/fake/path.pdf")
    end
  end
end

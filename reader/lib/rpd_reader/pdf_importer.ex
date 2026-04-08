defmodule RpdReader.PdfImporter do
  @moduledoc """
  Imports a PDF file as a chapter.

  The pipeline:
  1. Extract raw text via the configured `PdfExtractor` implementation.
  2. Process the raw text via the configured `PdfProcessor` implementation
     (per-series `pdf_processor` override takes precedence over the app config).
  3. Render `content_html` from the content string via Earmark.

  Returns a map of chapter attributes ready for `Catalog.create_chapter/3`.
  """

  alias RpdReader.Catalog.Series

  @doc """
  Import a PDF file as chapter attributes for the given series.

  Returns `{:ok, attrs}` where `attrs` contains:
  - `:title` — extracted from the first non-blank line
  - `:content` — cleaned body text (markdown)
  - `:content_html` — pre-rendered HTML
  - `:word_count` — word count of the body text
  - `:source` — `"pdf"`

  Returns `{:error, reason}` if extraction or processing fails.
  """
  @spec import(Series.t(), String.t()) ::
          {:ok,
           %{
             title: String.t(),
             content: String.t(),
             content_html: String.t(),
             word_count: non_neg_integer(),
             source: String.t()
           }}
          | {:error, term()}
  def import(%Series{} = series, path) do
    extractor = Application.get_env(:rpd_reader, :pdf_extractor, RpdReader.PdfExtractor.Pdftotext)
    processor = resolve_processor(series)

    with {:ok, raw_text} <- extractor.extract(path),
         {:ok, %{title: title, content: content, word_count: word_count}} <-
           processor.process(raw_text) do
      content_html = markdown_to_html(content)

      {:ok,
       %{
         title: title,
         content: content,
         content_html: content_html,
         word_count: word_count,
         source: "pdf"
       }}
    end
  end

  # ── Private ───────────────────────────────────────────────────────────────

  @spec resolve_processor(Series.t()) :: module()
  defp resolve_processor(%Series{pdf_processor: nil}) do
    Application.get_env(:rpd_reader, :pdf_processor, RpdReader.PdfProcessor.Standard)
  end

  defp resolve_processor(%Series{pdf_processor: module_name}) when is_binary(module_name) do
    String.to_existing_atom("Elixir.#{module_name}")
  end

  @spec markdown_to_html(String.t()) :: String.t()
  defp markdown_to_html(markdown) do
    case Earmark.as_html(markdown) do
      {:ok, html, _warnings} -> html
      {:error, html, _errors} -> html
    end
  end
end

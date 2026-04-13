defmodule RpdReader.PdfExtractor do
  @moduledoc """
  Behaviour for extracting raw text from a PDF file.

  Implementations call an external tool (e.g. `pdftotext`) and return the
  full text as a string.  The active implementation is configured via:

      config :rpd_reader, :pdf_extractor, RpdReader.PdfExtractor.Pdftotext
  """

  @doc """
  Extract content from the PDF file at `path`.

  Returns `{:ok, data}` on success — `data` is implementation-specific
  (a plain string for `Pdftotext`, a map `%{html: _, tsv: _}` for `Pdftohtml`).
  Returns `{:error, reason}` on failure.
  """
  @callback extract(path :: String.t()) :: {:ok, term()} | {:error, term()}
end

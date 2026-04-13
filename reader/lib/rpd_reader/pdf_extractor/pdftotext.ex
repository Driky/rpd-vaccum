defmodule RpdReader.PdfExtractor.Pdftotext do
  @moduledoc """
  PDF text extractor using the `pdftotext` system binary (from `poppler-utils`).

  Calls `pdftotext <path> -` which writes extracted text to stdout.
  On exit code 0 it returns `{:ok, text}`.
  On any non-zero exit code it returns `{:error, output}`.

  The active extractor is configured globally:

      config :rpd_reader, :pdf_extractor, RpdReader.PdfExtractor.Pdftotext

  An `Application.get_env(:rpd_reader, :__pdftotext_cmd_runner__)` test hook
  is supported so unit tests can mock the command without a real PDF or binary.
  """

  @behaviour RpdReader.PdfExtractor

  @doc """
  Extract raw text from the PDF at `path` using `pdftotext`.

  Returns `{:ok, text}` where `text` is the extracted content, or
  `{:error, output}` when `pdftotext` exits with a non-zero code.
  """
  @impl RpdReader.PdfExtractor
  @spec extract(String.t()) :: {:ok, String.t()} | {:error, term()}
  def extract(path) do
    cmd_fn = Application.get_env(:rpd_reader, :__pdftotext_cmd_runner__, &System.cmd/2)

    case cmd_fn.("pdftotext", [path, "-"]) do
      {text, 0} -> {:ok, text}
      {output, _exit_code} -> {:error, output}
    end
  end
end

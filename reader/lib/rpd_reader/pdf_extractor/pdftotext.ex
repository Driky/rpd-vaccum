defmodule RpdReader.PdfExtractor.Pdftotext do
  @moduledoc """
  PDF text extractor using the `pdftotext` CLI tool (part of `poppler-utils`).

  Calls `pdftotext -layout <path> -` which prints the extracted text to stdout.
  The active extractor is configured globally:

      config :rpd_reader, :pdf_extractor, RpdReader.PdfExtractor.Pdftotext
  """

  @behaviour RpdReader.PdfExtractor

  @doc """
  Extract text from the PDF at `path` using `pdftotext -layout`.

  Returns `{:ok, text}` on success or `{:error, reason}` on failure.
  """
  @impl RpdReader.PdfExtractor
  @spec extract(String.t()) :: {:ok, String.t()} | {:error, term()}
  def extract(path) do
    cmd_fn = Application.get_env(:rpd_reader, :__pdftotext_cmd_runner__, &System.cmd/2)

    try do
      case cmd_fn.("pdftotext", ["-layout", path, "-"]) do
        {text, 0} -> {:ok, text}
        {error, _exit_code} -> {:error, error}
      end
    rescue
      e -> {:error, e}
    end
  end
end

defmodule RpdReader.PdfExtractor.Pdftohtml do
  @moduledoc """
  PDF extractor using `pdftohtml` and `pdftotext -tsv` (both from `poppler-utils`).

  Runs two commands:
  - `pdftohtml -noframes -stdout <path>` — produces an HTML representation
    of the PDF, preserving font markup (`<b>`, `<i>`) and layout anchors.
  - `pdftotext -tsv <path> -` — produces a TSV with per-word bounding-box
    data, used by downstream processors for paragraph-gap detection.

  Returns `{:ok, %{html: html, tsv: tsv}}` when both succeed, or
  `{:error, reason}` when either command exits with a non-zero code.

  Test hooks:
  - `Application.get_env(:rpd_reader, :__pdf_html_cmd_runner__)` replaces
    the `pdftohtml` invocation.
  - `Application.get_env(:rpd_reader, :__pdf_tsv_cmd_runner__)` replaces
    the `pdftotext -tsv` invocation.
  """

  @behaviour RpdReader.PdfExtractor

  @doc """
  Extract HTML and TSV data from the PDF at `path`.

  Returns `{:ok, %{html: String.t(), tsv: String.t()}}` on success, or
  `{:error, reason}` if either command fails.
  """
  @impl RpdReader.PdfExtractor
  @spec extract(String.t()) :: {:ok, %{html: String.t(), tsv: String.t()}} | {:error, term()}
  def extract(path) do
    html_fn = Application.get_env(:rpd_reader, :__pdf_html_cmd_runner__, &System.cmd/2)
    tsv_fn = Application.get_env(:rpd_reader, :__pdf_tsv_cmd_runner__, &System.cmd/2)

    with {:ok, html} <- run_html(html_fn, path),
         {:ok, tsv} <- run_tsv(tsv_fn, path) do
      {:ok, %{html: html, tsv: tsv}}
    end
  end

  # ── Private ───────────────────────────────────────────────────────────────

  @spec run_html(function(), String.t()) :: {:ok, String.t()} | {:error, term()}
  defp run_html(cmd_fn, path) do
    case cmd_fn.("pdftohtml", ["-noframes", "-stdout", path]) do
      {html, 0} -> {:ok, html}
      {output, _code} -> {:error, output}
    end
  end

  @spec run_tsv(function(), String.t()) :: {:ok, String.t()} | {:error, term()}
  defp run_tsv(cmd_fn, path) do
    case cmd_fn.("pdftotext", ["-tsv", path, "-"]) do
      {tsv, 0} -> {:ok, tsv}
      {output, _code} -> {:error, output}
    end
  end
end

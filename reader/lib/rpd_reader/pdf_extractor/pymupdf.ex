defmodule RpdReader.PdfExtractor.Pymupdf do
  @moduledoc """
  PDF text extractor using `scrapper pdf-extract` (pymupdf-backed).

  Invokes the scrapper CLI with the same executable resolution as `ScrapperLive`:
  tries `scrapper` on PATH first, falls back to `uv run scrapper`.

  The active extractor is configured globally:

      config :rpd_reader, :pdf_extractor, RpdReader.PdfExtractor.Pymupdf
  """

  @behaviour RpdReader.PdfExtractor

  @doc """
  Extract formatted text from the PDF at `path` using `scrapper pdf-extract`.

  Returns `{:ok, text}` where `text` contains markdown italic/bold markers
  and blank lines between paragraphs, or `{:error, reason}` on failure.
  """
  @impl RpdReader.PdfExtractor
  @spec extract(String.t()) :: {:ok, String.t()} | {:error, term()}
  def extract(path) do
    cmd_fn = Application.get_env(:rpd_reader, :__pymupdf_cmd_runner__, &System.cmd/2)
    {exec, base_args} = scrapper_executable()

    try do
      case cmd_fn.(exec, base_args ++ ["pdf-extract", path]) do
        {text, 0} -> {:ok, text}
        {error, _exit_code} -> {:error, error}
      end
    rescue
      e -> {:error, e}
    end
  end

  # ── Private ───────────────────────────────────────────────────────────────

  # When a test mock is installed for :__pymupdf_cmd_runner__, skip the real
  # PATH lookup — the mock will handle the entire call anyway.
  @spec scrapper_executable() :: {String.t(), [String.t()]}
  defp scrapper_executable do
    if Application.get_env(:rpd_reader, :__pymupdf_cmd_runner__) do
      {"scrapper", []}
    else
      case System.find_executable("scrapper") do
        nil ->
          uv = System.find_executable("uv") || raise "Neither 'scrapper' nor 'uv' found in PATH"
          {uv, ["run", "scrapper"]}

        path ->
          {path, []}
      end
    end
  end
end

defmodule RpdReader.PdfProcessor do
  @moduledoc """
  Behaviour for processing raw PDF text into structured chapter data.

  Implementations parse extracted text and return a map with `title`,
  `content` (markdown), and `word_count`. The active default implementation
  is configured via:

      config :rpd_reader, :pdf_processor, RpdReader.PdfProcessor.Standard

  A per-series override can be set via `series.pdf_processor` (a string
  module name), which takes precedence over the config default.
  """

  @doc """
  Process raw PDF text into structured chapter data.

  Returns `{:ok, %{title: String.t(), content: String.t(), word_count: non_neg_integer()}}`
  on success or `{:error, term()}` on failure.
  """
  @callback process(raw_text :: String.t()) ::
              {:ok, %{title: String.t(), content: String.t(), word_count: non_neg_integer()}}
              | {:error, term()}
end

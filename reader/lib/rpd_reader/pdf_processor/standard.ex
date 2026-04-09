defmodule RpdReader.PdfProcessor.Standard do
  @moduledoc """
  Standard PDF text processor.

  Strips page numbers (lone-number lines) and word-count footers, extracts
  the title from the first non-blank line, and normalises the body text.
  """

  @behaviour RpdReader.PdfProcessor

  @doc """
  Process raw PDF text into structured chapter data.

  - Title: the first non-blank line.
  - Content: all remaining non-blank lines, with page numbers and word-count
    footers removed.
  - Word count: word count of the cleaned body text.

  Returns `{:error, :blank_input}` when the input has no usable content.
  """
  @impl RpdReader.PdfProcessor
  @spec process(String.t()) ::
          {:ok, %{title: String.t(), content: String.t(), word_count: non_neg_integer()}}
          | {:error, term()}
  def process(raw_text) do
    lines = String.split(raw_text, "\n")

    case Enum.find_index(lines, &(not blank_line?(&1))) do
      nil ->
        {:error, :blank_input}

      title_idx ->
        title = lines |> Enum.at(title_idx) |> String.trim()

        body_lines =
          lines
          |> Enum.drop(title_idx + 1)
          |> Enum.reject(&(page_number_line?(&1) or word_count_line?(&1)))

        content = Enum.join(body_lines, "\n") |> String.trim()
        word_count = count_words(content)

        {:ok, %{title: title, content: content, word_count: word_count}}
    end
  end

  # ── Private helpers ───────────────────────────────────────────────────────

  @spec blank_line?(String.t()) :: boolean()
  defp blank_line?(line), do: String.trim(line) == ""

  # A lone number (page number) — digits only, optional whitespace
  @spec page_number_line?(String.t()) :: boolean()
  defp page_number_line?(line), do: Regex.match?(~r/^\s*\d+\s*$/, line)

  # Word count lines like "1,234 words" or "500 words"
  @spec word_count_line?(String.t()) :: boolean()
  defp word_count_line?(line),
    do: Regex.match?(~r/^\s*[\d,]+\s+words?\s*$/i, line)

  @spec count_words(String.t()) :: non_neg_integer()
  defp count_words(text) do
    text
    |> String.split(~r/\s+/, trim: true)
    |> length()
  end
end

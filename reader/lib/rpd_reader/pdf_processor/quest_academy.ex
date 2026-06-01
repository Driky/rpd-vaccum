defmodule RpdReader.PdfProcessor.QuestAcademy do
  @moduledoc """
  PDF text processor for the Quest Academy series.

  Consumes `%{html: String.t(), tsv: String.t()}` produced by
  `RpdReader.PdfExtractor.Pdftohtml`. Unlike `HtmlAware`, this processor
  replaces `<br/>` with `"\\n"` before splitting the title, which is the
  key fix for chapters 61+ where no `<b>` title tag is present and the
  missing `\\n` boundary caused the plain-text title extractor to
  concatenate the title with the full first paragraph, exceeding the
  `varchar(255)` title column limit.

  Paragraph detection is based on blank lines (double `\\n`) in the HTML
  output rather than TSV bounding-box gap analysis.
  """

  @behaviour RpdReader.PdfProcessor

  @doc """
  Process a `%{html: String.t(), tsv: String.t()}` map into structured chapter data.

  Returns `{:ok, %{title, content, word_count}}` or `{:error, :blank_input}`.
  """
  @impl RpdReader.PdfProcessor
  @spec process(term()) ::
          {:ok, %{title: String.t(), content: String.t(), word_count: non_neg_integer()}}
          | {:error, term()}
  def process(%{html: html}) when is_binary(html) do
    if blank?(html), do: {:error, :blank_input}, else: do_process(html)
  end

  def process(_), do: {:error, :blank_input}

  # ── Private ───────────────────────────────────────────────────────────────

  @spec blank?(String.t()) :: boolean()
  defp blank?(str), do: String.trim(str) == ""

  @spec do_process(String.t()) :: {:ok, map()} | {:error, atom()}
  defp do_process(html) do
    preprocessed = preprocess_html(html)

    case split_title_and_body(preprocessed) do
      nil ->
        {:error, :blank_input}

      {title, body_html} ->
        content = build_content(body_html) |> String.trim()
        {:ok, %{title: title, content: content, word_count: count_words(content)}}
    end
  end

  @doc false
  @spec preprocess_html(String.t()) :: String.t()
  defp preprocess_html(html) do
    html
    |> String.replace("&#160;", " ")
    |> String.replace("&nbsp;", " ")
    |> decode_numeric_entities()
    |> String.replace(~r/<!DOCTYPE[^>]*>/i, "")
    |> String.replace(~r/<head>.*?<\/head>/si, "")
    |> String.replace(~r/<style[^>]*>.*?<\/style>/si, "")
    |> String.replace(~r/<br\s*\/?>\n?/, "\n")
    |> String.replace("\f", "")
    |> String.replace(~r/<a\s[^>]*name=[^>]*>(\s*<\/a>)?/i, "")
    |> String.replace(~r/<hr\s*\/?>/, "")
  end

  @spec decode_numeric_entities(String.t()) :: String.t()
  defp decode_numeric_entities(html) do
    Regex.replace(~r/&#(\d+);/, html, fn _full, codepoint ->
      n = String.to_integer(codepoint)
      if n > 31, do: <<n::utf8>>, else: ""
    end)
  end

  # Try first <b>...</b>; fall back to first non-blank line from plain text.
  @spec split_title_and_body(String.t()) :: {String.t(), String.t()} | nil
  defp split_title_and_body(html) do
    case Regex.run(~r/<b>(.*?)<\/b>/si, html) do
      [full_match, inner] ->
        title = inner |> strip_tags() |> String.trim()

        body =
          html
          |> String.replace(full_match, "", global: false)
          |> String.replace(~r/<\/?(html|body|head|title)[^>]*>/i, "")

        {title, body}

      nil ->
        split_title_plain_text(html)
    end
  end

  @spec split_title_plain_text(String.t()) :: {String.t(), String.t()} | nil
  defp split_title_plain_text(html) do
    plain = strip_tags(html)

    case String.split(plain, ~r/\n+/, trim: true) do
      [] ->
        nil

      [first | _] ->
        title = String.trim(first)

        if title == "" do
          nil
        else
          body =
            html
            |> String.replace(title, "", global: false)
            |> String.replace(~r/<\/?(html|body|head|title)[^>]*>/i, "")

          {title, body}
        end
    end
  end

  @spec strip_tags(String.t()) :: String.t()
  defp strip_tags(str), do: Regex.replace(~r/<[^>]+>/, str, "")

  @doc false
  @spec build_content(String.t()) :: String.t()
  defp build_content(html) do
    # Apply <i> and <b> markdown conversion before stripping tags.
    formatted =
      html
      |> then(
        &Regex.replace(~r/<i>(.*?)<\/i>/si, &1, fn _, inner -> "*#{String.trim(inner)}*" end)
      )
      |> then(
        &Regex.replace(~r/<b>(.*?)<\/b>/si, &1, fn _, inner -> "**#{String.trim(inner)}**" end)
      )
      |> strip_tags()

    # Split on double newlines (paragraph breaks), join single newlines (soft-wraps) with space.
    formatted
    |> String.split(~r/\n{2,}/, trim: false)
    |> Enum.map(fn paragraph ->
      paragraph
      |> String.split("\n", trim: true)
      |> Enum.join(" ")
    end)
    |> Enum.reject(&(String.trim(&1) == ""))
    |> Enum.join("\n\n")
  end

  @spec count_words(String.t()) :: non_neg_integer()
  defp count_words(content) do
    content
    |> String.replace(~r/\*+/, "")
    |> String.split(~r/\s+/, trim: true)
    |> length()
  end
end

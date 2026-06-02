defmodule RpdReader.PdfProcessor.QuestAcademy do
  @moduledoc """
  PDF text processor for the Quest Academy series.

  Consumes `%{html: String.t(), tsv: String.t()}` produced by
  `RpdReader.PdfExtractor.Pdftohtml`. Unlike `HtmlAware`, this processor
  handles the pdftohtml 0.36 paragraph structure correctly: each HTML line
  is one paragraph, and `<br/>` tags within a line are soft-wraps (joined
  with a space). The `<br/>\\n` at the end of each line marks the paragraph
  boundary and becomes `\\n\\n` in the output.

  This is the key fix for chapters 61+ where no `<b>` title tag is present:
  the title is extracted as the text before the first `<br/>`, not from the
  first newline-separated plain-text line.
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
    # preprocess_html does NOT touch <br/> — title extraction and paragraph
    # detection both depend on their position relative to \n.
    preprocessed = preprocess_html(html)

    case split_title_and_body(preprocessed) do
      nil ->
        {:error, :blank_input}

      {title, body_html} ->
        # convert_br_tags must run AFTER title extraction so we can still see
        # <br/> positions when splitting the title from the body.
        body = convert_br_tags(body_html)
        content = build_content(body) |> String.trim()
        {:ok, %{title: title, content: content, word_count: count_words(content)}}
    end
  end

  # Normalise raw pdftohtml output. Intentionally does NOT replace <br/> here —
  # those are needed for title extraction (split_title_plain_text) and paragraph
  # detection (convert_br_tags).
  @spec preprocess_html(String.t()) :: String.t()
  defp preprocess_html(html) do
    html
    |> String.replace("&#160;", " ")
    |> String.replace("&nbsp;", " ")
    |> decode_numeric_entities()
    |> String.replace(~r/<!DOCTYPE[^>]*>/i, "")
    |> String.replace(~r/<head>.*?<\/head>/si, "")
    |> String.replace(~r/<style[^>]*>.*?<\/style>/si, "")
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

  # Convert <br/> tags based on their position relative to newlines:
  #   <br/>\n  →  \n\n   (end of HTML line = paragraph break)
  #   <br/>    →  " "    (within HTML line = soft-wrap join)
  @spec convert_br_tags(String.t()) :: String.t()
  defp convert_br_tags(html) do
    html
    |> String.replace(~r/<br\s*\/?>(\n)/, "\n\n")
    |> String.replace(~r/<br\s*\/?>/, " ")
  end

  # Try first <b>...</b>; fall back to text before the first <br/> tag.
  @spec split_title_and_body(String.t()) :: {String.t(), String.t()} | nil
  defp split_title_and_body(html) do
    case Regex.run(~r/<b>(.*?)<\/b>/si, html) do
      [full_match, inner] ->
        title = inner |> strip_tags() |> String.trim()
        body = html |> String.replace(full_match, "", global: false) |> strip_wrapper_tags()
        {title, body}

      nil ->
        split_title_plain_text(html)
    end
  end

  # Extract title as the text before the first <br/> tag.
  # pdftohtml 0.36 puts the title and first paragraph on the same HTML line,
  # separated by <br/>. This is the only reliable delimiter for new-format chapters.
  @spec split_title_plain_text(String.t()) :: {String.t(), String.t()} | nil
  defp split_title_plain_text(html) do
    case Regex.run(~r/\A(.*?)<br\s*\/?>/si, html) do
      [full_match, before_br] ->
        title = before_br |> strip_tags() |> String.trim()
        body = html |> String.replace(full_match, "", global: false) |> strip_wrapper_tags()
        make_title_body(title, body)

      nil ->
        # No <br/> found — fall back to first non-blank plain-text line
        case html |> strip_tags() |> String.split(~r/\n+/, trim: true) do
          [] ->
            nil

          [first | _] ->
            title = String.trim(first)
            body = html |> String.replace(title, "", global: false) |> strip_wrapper_tags()
            make_title_body(title, body)
        end
    end
  end

  @spec make_title_body(String.t(), String.t()) :: {String.t(), String.t()} | nil
  defp make_title_body("", _body), do: nil
  defp make_title_body(title, body), do: {title, body}

  @spec strip_wrapper_tags(String.t()) :: String.t()
  defp strip_wrapper_tags(html),
    do: String.replace(html, ~r/<\/?(html|body|head|title)[^>]*>/i, "")

  @spec strip_tags(String.t()) :: String.t()
  defp strip_tags(str), do: Regex.replace(~r/<[^>]+>/, str, "")

  @doc false
  @spec build_content(String.t()) :: String.t()
  defp build_content(html) do
    formatted =
      html
      |> then(
        &Regex.replace(~r/<i>(.*?)<\/i>/si, &1, fn _, inner -> "*#{String.trim(inner)}*" end)
      )
      |> then(
        &Regex.replace(~r/<b>(.*?)<\/b>/si, &1, fn _, inner -> "**#{String.trim(inner)}**" end)
      )
      |> strip_tags()

    # Split on paragraph breaks, then join soft-wrapped lines within each paragraph.
    formatted
    |> String.split(~r/\n{2,}/, trim: false)
    |> Enum.map(fn paragraph ->
      paragraph
      |> String.split("\n", trim: true)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))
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

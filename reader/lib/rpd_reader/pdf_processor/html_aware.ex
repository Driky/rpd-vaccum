defmodule RpdReader.PdfProcessor.HtmlAware do
  @moduledoc """
  PDF text processor that uses pdftohtml HTML output for formatting markers
  and pdftotext TSV output for paragraph detection.

  Input is a `%{html: String.t(), tsv: String.t()}` map produced by
  `RpdReader.PdfExtractor.Pdftohtml`.

  Title is extracted from the first `<b>...</b>` element; when no bold tag is
  present the first non-blank plain-text line is used instead. Body `<b>` tags
  become `**...**`, `<i>` tags become `*...*`. TSV word bounding-boxes drive
  paragraph detection: a vertical gap between consecutive lines greater than
  the line height inserts a blank line; a smaller gap joins lines with a space.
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
  def process(%{html: html, tsv: tsv}) when is_binary(html) do
    if blank?(html), do: {:error, :blank_input}, else: do_process(html, tsv)
  end

  def process(_), do: {:error, :blank_input}

  # ── Private ───────────────────────────────────────────────────────────────

  @spec blank?(String.t()) :: boolean()
  defp blank?(str), do: String.trim(str) == ""

  @spec do_process(String.t(), String.t()) :: {:ok, map()} | {:error, atom()}
  defp do_process(html, tsv) do
    html = preprocess_html(html)

    case split_title_and_body(html) do
      nil ->
        {:error, :blank_input}

      {title, body_html} ->
        chunks = html_to_chunks(body_html)
        line_groups = parse_tsv(tsv)

        content =
          build_content(line_groups, chunks)
          |> split_bullet_lines()
          |> split_italic_notification_headers()
          |> String.trim()

        {:ok, %{title: title, content: content, word_count: count_words(content)}}
    end
  end

  # Normalise raw pdftohtml output before further parsing:
  # 1. Decode &#160; / &nbsp; non-breaking spaces so word boundaries are plain spaces.
  # 2. Decode all remaining &#NNN; numeric entities (codepoints > 31) to Unicode chars.
  # 3. Strip <!DOCTYPE ...> declaration.
  # 4. Strip the full <head>…</head> block (removes embedded <style> CSS).
  # 5. Strip any remaining <style>…</style> blocks as a safety net.
  # 6. Strip <br/> line-break tags before chunk parsing to prevent raw HTML in content.
  # 7. Strip \f (form-feed page separators), <a name=…> anchors, and <hr/> tags.
  @spec preprocess_html(String.t()) :: String.t()
  defp preprocess_html(html) do
    html
    |> String.replace("&#160;", " ")
    |> String.replace("&nbsp;", " ")
    |> decode_numeric_entities()
    |> String.replace(~r/<!DOCTYPE[^>]*>/i, "")
    |> String.replace(~r/<head>.*?<\/head>/si, "")
    |> String.replace(~r/<style[^>]*>.*?<\/style>/si, "")
    |> String.replace(~r/<br\s*\/?>/, "")
    |> String.replace("\f", "")
    |> String.replace(~r/<a\s[^>]*name=[^>]*>(\s*<\/a>)?/i, "")
    |> String.replace(~r/<hr\s*\/?>/, "")
  end

  # Decode &#NNN; numeric HTML entities to their Unicode characters.
  # Codepoints ≤ 31 (control characters) are dropped. The &#160; → space replacement
  # in preprocess_html/1 runs first, so non-breaking spaces normalise to ASCII spaces.
  @spec decode_numeric_entities(String.t()) :: String.t()
  defp decode_numeric_entities(html) do
    Regex.replace(~r/&#(\d+);/, html, fn _full, codepoint ->
      n = String.to_integer(codepoint)
      if n > 31, do: <<n::utf8>>, else: ""
    end)
  end

  # Find first <b>...</b>, return {title_text, body_html_without_title}.
  # Falls back to the first non-blank plain-text line when no <b> tag is present.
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
        # Fallback: no bold tag — use first non-blank plain-text line as title
        split_title_plain_text(html)
    end
  end

  # Extract title from the first non-blank plain-text line when no <b> tag exists.
  @spec split_title_plain_text(String.t()) :: {String.t(), String.t()} | nil
  defp split_title_plain_text(html) do
    case html |> strip_tags() |> String.split(~r/\n+/, trim: true) do
      [] ->
        nil

      [first | _] ->
        build_plain_title(html, String.trim(first))
    end
  end

  @spec build_plain_title(String.t(), String.t()) :: {String.t(), String.t()} | nil
  defp build_plain_title(_html, ""), do: nil

  defp build_plain_title(html, title) do
    body =
      html
      |> String.replace(title, "", global: false)
      |> String.replace(~r/<\/?(html|body|head|title)[^>]*>/i, "")

    {title, body}
  end

  @spec strip_tags(String.t()) :: String.t()
  defp strip_tags(str), do: Regex.replace(~r/<[^>]+>/, str, "")

  # Parse body HTML into [{word_list, formatted_text}] chunks.
  # Bold/italic spans are kept as a single multi-word chunk; plain words are individual.
  @spec html_to_chunks(String.t()) :: [{[String.t()], String.t()}]
  defp html_to_chunks(html) do
    # Erlang/Elixir regex drops trailing non-participating capture groups in
    # alternation, so each alternative returns a different number of elements:
    #   <b> match → [full, bold_text]          (2 elements)
    #   <i> match → [full, "", italic_text]    (3 elements)
    #   plain     → [full, "", "", plain_text] (4 elements)
    Regex.scan(~r/<b>(.*?)<\/b>|<i>(.*?)<\/i>|([^<]+)/si, html)
    |> Enum.flat_map(fn
      [_, bold] ->
        words = tokenize(bold)
        if words == [], do: [], else: [{words, "**#{String.trim(bold)}**"}]

      [_, _g1, italic] ->
        words = tokenize(italic)
        if words == [], do: [], else: [{words, "*#{String.trim(italic)}*"}]

      [_, _g1, _g2, plain] ->
        plain |> tokenize() |> Enum.map(&{[&1], &1})

      _ ->
        []
    end)
  end

  @spec tokenize(String.t()) :: [String.t()]
  defp tokenize(text), do: String.split(text, ~r/\s+/, trim: true)

  # Parse TSV into [{top, height, [word]}] line groups, ordered by appearance.
  # Supports the 12-column pdftotext -tsv format (poppler 0.86+):
  #   level page_num par_num block_num line_num word_num left top width height conf text
  # Only level-5 rows (individual words) are included; float top/height values are parsed
  # with Float.parse so decimal coordinates do not cause conversion errors.
  @spec parse_tsv(String.t()) :: [{float(), float(), [String.t()]}]
  defp parse_tsv(tsv) do
    tsv
    |> String.split("\n", trim: true)
    |> Enum.drop(1)
    |> Enum.with_index()
    |> Enum.reduce([], fn {row, idx}, acc ->
      accumulate_tsv_row(String.split(row, "\t"), idx, acc)
    end)
    |> Enum.reverse()
    |> Enum.chunk_by(fn {_i, top, _h, _t} -> top end)
    |> Enum.map(fn group ->
      {_, top, height, _} = hd(group)
      words = Enum.map(group, fn {_, _, _, text} -> text end)
      {top, height, words}
    end)
  end

  # Accumulate a single level-5 TSV row into the acc list, parsing float coordinates.
  # Non-word rows (level != "5") and rows with unparseable coordinates are skipped.
  @spec accumulate_tsv_row([String.t()], non_neg_integer(), list()) :: list()
  defp accumulate_tsv_row(
         ["5", _pg, _par, _blk, _ln, _wn, _left, top, _width, height, _conf, text],
         idx,
         acc
       ) do
    case {Float.parse(top), Float.parse(height)} do
      {{t, _}, {h, _}} -> [{idx, t, h, text} | acc]
      _ -> acc
    end
  end

  defp accumulate_tsv_row(_, _idx, acc), do: acc

  # Build the content string from TSV line groups + HTML chunks.
  @spec build_content(
          [{float(), float(), [String.t()]}],
          [{[String.t()], String.t()}]
        ) :: String.t()
  defp build_content([], chunks) do
    Enum.map_join(chunks, " ", fn {_words, fmt} -> fmt end)
  end

  defp build_content(line_groups, chunks) do
    {parts, _} =
      line_groups
      |> Enum.with_index()
      |> Enum.reduce({[], chunks}, fn {{top, _height, tsv_words}, line_idx}, {parts, queue} ->
        separator = line_separator(line_groups, line_idx, top)
        {line_text, new_queue} = consume_line(tsv_words, queue)
        {parts ++ [separator <> line_text], new_queue}
      end)

    Enum.join(parts)
  end

  @spec line_separator(
          [{float(), float(), [String.t()]}],
          non_neg_integer(),
          float()
        ) :: String.t()
  defp line_separator(_line_groups, 0, _top), do: ""

  defp line_separator(line_groups, line_idx, top) do
    {prev_top, prev_height, _} = Enum.at(line_groups, line_idx - 1)
    if top - prev_top > prev_height, do: "\n\n", else: " "
  end

  # Consume TSV words from the chunk queue, return formatted line text + remaining queue.
  @spec consume_line([String.t()], [{[String.t()], String.t()}]) ::
          {String.t(), [{[String.t()], String.t()}]}
  defp consume_line(tsv_words, chunks) do
    {formatted_rev, remaining} = do_consume(tsv_words, chunks, [])
    {formatted_rev |> Enum.reverse() |> Enum.join(" "), remaining}
  end

  defp do_consume([], queue, acc), do: {acc, queue}

  defp do_consume(tsv_words, [], acc) do
    {[Enum.join(tsv_words, " ") | acc], []}
  end

  defp do_consume(tsv_words, [{chunk_words, chunk_fmt} | rest_chunks] = queue, acc) do
    if list_starts_with?(tsv_words, chunk_words) do
      remaining = Enum.drop(tsv_words, length(chunk_words))
      do_consume(remaining, rest_chunks, [chunk_fmt | acc])
    else
      [tsv_word | rest_tsv] = tsv_words
      do_consume(rest_tsv, queue, [tsv_word | acc])
    end
  end

  @spec list_starts_with?([String.t()], [String.t()]) :: boolean()
  defp list_starts_with?(list, prefix),
    do: Enum.take(list, length(prefix)) == prefix

  # Replace every bullet character (with optional preceding space) with a paragraph
  # break + bullet, so notification-block items each appear on their own paragraph.
  # Applied after build_content and before String.trim so leading bullets are trimmed.
  @spec split_bullet_lines(String.t()) :: String.t()
  defp split_bullet_lines(content) do
    String.replace(content, ~r/ ?• /, "\n\n• ")
  end

  # Insert a paragraph break between an italic span ending in sentence-terminal
  # punctuation (?!.) and a following bold span (notification header pattern).
  # Only spans ending with ?/!/. trigger the split; other italics stay joined.
  @spec split_italic_notification_headers(String.t()) :: String.t()
  defp split_italic_notification_headers(content) do
    String.replace(content, ~r/(\*[^*\n]+[?!.]\*)\s+(\*\*)/, "\\1\n\n\\2")
  end

  @spec count_words(String.t()) :: non_neg_integer()
  defp count_words(content) do
    content
    |> String.replace(~r/\*+/, "")
    |> String.split(~r/\s+/, trim: true)
    |> length()
  end
end

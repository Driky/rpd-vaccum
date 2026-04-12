## Context

Three bugs were discovered after deploying the multi-site scraper change. Scraping of webnoveltranslations.com crashes at chapter 678 because the novel uses `<CharacterName>` notation (e.g. `<Gluttony>`) that the Earmark markdown renderer misparses as an unclosed HTML tag. The crash kills the LiveView process and terminates the Port, stopping all scraping after chapter 677. A secondary cosmetic bug causes each chapter to appear twice in the scrapper UI log. A third bug makes the `list` CLI command crash for Madara URLs.

## Goals / Non-Goals

**Goals:**
- Scraping of webnoveltranslations.com completes all available chapters without crashing
- `<CharacterName>` notations are preserved visually in the reader
- Each chapter appears exactly once in the scrapper UI log
- `list` CLI works for both RAPID and Madara URLs

**Non-Goals:**
- Changes to how chapters are displayed or stored beyond the Earmark fix
- Changes to other scraper adapters
- Changes to the JSONL protocol

## Decisions

### D1 — Fix angle-bracket text in the scrapper, not the reader

The root cause is that `_convert_inline` in `madara.py` passes `NavigableString` content through raw. When the source HTML contains `&lt;Gluttony&gt;` (HTML entities), BeautifulSoup decodes them to literal `<Gluttony>` text, which then appears in the markdown and confuses Earmark.

**Decision**: escape `<` → `&lt;` and `>` → `&gt;` in `NavigableString` content inside `_convert_inline`. This is the right layer: the scrapper's job is to convert site HTML to clean markdown; angle brackets from decoded entities are always text, never markup.

**Alternative considered**: escape in the reader before calling Earmark. Rejected — this would require the reader to understand the scrapper's content format, and the fix doesn't belong at the persistence layer.

### D2 — Also make the reader defensive against Earmark errors

Even with the scrapper fix, `upsert_scraped_chapter` should follow the same pattern already used in `seed_from_files.ex` and `pdf_importer.ex`:

```elixir
case Earmark.as_html(content) do
  {:ok, html, _} -> html
  {:error, html, errors} ->
    Logger.warning("Earmark errors in scraped chapter: #{inspect(errors)}")
    html
end
```

**Decision**: use the partial HTML on error (Earmark still renders usable output) and log via `Logger.warning`. No LiveView-level log — the scrapper fix makes this path unreachable in normal usage, so it's a silent safety net.

**Alternative considered**: surface warnings in the LiveView log by changing the return type of `upsert_scraped_chapter`. Rejected — it complicates the Catalog API and its tests for a path that should never be reached after the scrapper fix.

### D3 — Remove the reader's redundant chapter log echo

The scrapper emits `{"type": "log", "message": "Chapter N — Title (N,NNN words)"}` for each chapter. The reader's `handle_chapter_line` independently calls `append_log` with the same info (but without comma formatting), resulting in each chapter appearing twice in the UI log.

**Decision**: remove the `append_log` call from `handle_chapter_line`. The scrapper's log event is authoritative and has better formatting. Reader stays silent on successful chapter writes.

### D4 — Fix the `list` command with a one-liner

`cli.py:216` hardcodes `RapidClient()` instead of calling `_make_client(url)`. The `scrape` command already does this correctly.

**Decision**: replace `RapidClient()` with `_make_client(url)` in the `list` command.

## Risks / Trade-offs

- [Escaping NavigableString content] If a Madara site intentionally stores literal `<` or `>` as HTML entities for non-character-name purposes (e.g. math expressions like `x > y`), they will be double-escaped (`&gt;`). The reader will display them correctly (as `>`), so this is acceptable.
- [Silent reader on success] Removing the reader's log echo means if `upsert_scraped_chapter` silently fails (hypothetical), there's no per-chapter confirmation in the LiveView log. The scrapper log still shows the chapter was fetched; the done event shows total counts.

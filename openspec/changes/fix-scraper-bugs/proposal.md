## Why

Three bugs in the multi-site scraper flow cause scraping of webnoveltranslations.com to crash at chapter 678, display each chapter twice in the scrapper UI log, and break the `list` CLI command for Madara URLs.

## What Changes

- **Scrapper `_convert_inline`**: escape `<` → `&lt;` and `>` → `&gt;` in `NavigableString` content so angle-bracket character names (e.g. `<Gluttony>`) are preserved as text in the rendered output and do not confuse Earmark
- **Reader `upsert_scraped_chapter`**: replace bare `{:ok, html, _} = Earmark.as_html(content)` match with a `case` expression handling both `:ok` and `:error` (matching the pattern already used in `seed_from_files.ex` and `pdf_importer.ex`); log Earmark warnings via `Logger.warning`
- **Reader `ScrapperLive.handle_chapter_line`**: remove the redundant `append_log` call; the scrapper already emits a `"log"` JSONL event with comma-formatted word count for each chapter
- **Scrapper `list` CLI command**: replace `RapidClient()` with `_make_client(url)` so the `list` command uses the correct adapter for Madara URLs

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `web-scraping`: Madara content extraction must escape angle-bracket sequences in plain text; scrape log must show each chapter exactly once

## Impact

- `scrapper/src/scrapper/adapters/madara.py` — `_convert_inline`
- `scrapper/src/scrapper/cli.py` — `list` command
- `reader/lib/rpd_reader/catalog.ex` — `upsert_scraped_chapter`
- `reader/lib/rpd_reader_web/live/scrapper_live.ex` — `handle_chapter_line`

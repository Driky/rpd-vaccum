## Context

The scrapper currently has a single `RapidClient` class in `client.py` that is directly instantiated by `cli.py`. Adding a second site requires splitting the site-specific logic into swappable adapters without changing the JSONL output contract consumed by `ScrapperLive`.

On the reader side, `ScrapperLive` triggers scraping by accepting a URL from a top-level form. There is no persistence of which URLs have been used for a series, so users must retype URLs on every invocation.

## Goals / Non-Goals

**Goals:**
- Introduce a `SiteAdapter` protocol so new sites can be added with minimal CLI changes
- Implement a `MadaraClient` for webnoveltranslations.com (and any Madara-theme site)
- Add `--slug` override to the scrapper CLI to decouple series identity from URL path
- Persist per-series source URLs in a `series_sources` DB table
- Add series card quick-rescrape and new-URL affordances to `ScrapperLive`

**Non-Goals:**
- Supporting sites beyond RAPID and webnoveltranslations.com in this change
- Automatic site detection beyond domain matching
- Migrating existing scraped data to the new schema
- Supporting volumed series from Madara sites

## Decisions

### D1: Protocol-based adapters over a base class

`SiteAdapter` is defined as a `typing.Protocol`. Adapters are independent classes that satisfy the protocol structurally; no inheritance needed. This avoids coupling `RapidClient` to a new base class and keeps the move from `client.py` to `adapters/rapid.py` a pure rename.

**Alternative considered**: Abstract base class (`abc.ABC`). Rejected because it requires `RapidClient` to explicitly inherit and implement abstract methods, making the refactor more invasive.

### D2: Slug override is CLI-only, output-layer only

The `--slug` flag affects only two things: the `slug` field in the `{"type":"series"}` JSONL event, and the output directory name. Adapters receive the URL and do their work unmodified. The slug is never passed into an adapter.

**Alternative considered**: Pass slug into the adapter so it can use it in API calls. Rejected — adapters use site-internal identifiers (RAPID UUID, Madara URL path); the human-readable slug is only meaningful to the reader.

### D3: BeautifulSoup4 for Madara HTML parsing

`MadaraClient` uses `bs4` to parse series pages and chapter content. The existing `RapidClient` uses `re` for light HTML parsing (OG meta tags), which is acceptable for attribute extraction but fragile for extracting structured content like a list of `<p>` tags with inline formatting.

**Alternative considered**: Keep regex throughout. Rejected — inline markup (`<em>`, `<strong>`) in chapter paragraphs makes regex conversion to markdown error-prone.

### D4: `series_sources` as a separate table (not a column on `series`)

A dedicated table allows one series to accumulate multiple source URLs over time, tracks `last_used_at` per URL, and keeps the `series` table schema stable.

**Alternative considered**: `scrape_urls` as a JSON text column on `series`. Rejected — requires a custom Ecto type for SQLite array serialisation and loses per-URL metadata.

### D5: URL saved on `series` JSONL event, not on form submit

`add_source_url/2` is called from `ScrapperLive`'s `handle_series/2` handler, after the scrapper confirms the series is reachable and returns its slug. Saving earlier (on form submit) would persist URLs for failed or mistyped inputs.

### D6: Two new `ScrapperLive` events, not one

`rescrape` (existing series + known URL) and `scrape_with_new_url` (existing series + new URL) are separate events. They share 90% of implementation (compute `--last N`, open Port, pass `--slug`) but differ in that `scrape_with_new_url` must also validate and save the URL. Keeping them separate makes each handler's intent clear.

**Alternative considered**: Single `scrape_from_card` event with a flag. Rejected — branching on a flag inside a single handler is harder to test and reason about.

### D7: Series card expansion via LiveView assign, not CSS `<details>`

An `expanded_series_slug` assign on the socket controls which card shows its inline controls. This keeps the toggle server-driven and testable, and avoids CSS-only state that LiveView tests cannot observe.

## Risks / Trade-offs

- **Slug collision across sites**: If RAPID and a Madara site use different slugs for the same series, scraping the Madara URL from the top form (no `--slug`) creates a second series record. Mitigation: the series card's "new URL" input always passes `--slug`, so existing series are safe. New series from the top form inherit whatever slug the site uses — same risk as today.
- **Madara chapter numbering**: Madara chapter titles are "Chapter N" strings; chapter numbers are extracted from the URL path (`/chapter-989/`). If a site uses non-numeric chapter slugs, extraction fails. Mitigation: `MadaraClient` validates extracted numbers and raises a clear error.
- **Madara chapter list completeness**: Chapters on Madara sites are **always** loaded via AJAX — the initial HTML page response contains an empty `#manga-chapters-holder` div. The JS client (`madara-core/script.js`) fires a POST to `{series_url}ajax/chapters/?t=1` to populate it. `MadaraClient` must use this endpoint directly rather than parsing the series page HTML. If the response contains a pagination element, subsequent pages are fetched by incrementing the `t` parameter. Verified across three series on webnoveltranslations.com: all chapters arrive in a single `t=1` response with no pagination.
- **Madara chapter URL slugs**: Some series use slug-style chapter URLs (e.g. `/chapter-55-a-weird-little-shop/`) rather than bare numeric URLs (e.g. `/chapter-55/`). `_extract_chapter_number` must extract the leading integer from the chapter path segment, ignoring any trailing title suffix.

## Migration Plan

1. Deploy scrapper changes (new adapters, `--slug` flag) — fully backward-compatible, RAPID behaviour unchanged
2. Deploy reader migration (`series_sources` table) via `mix ecto.migrate`
3. Deploy reader code (Catalog functions, ScrapperLive UI)
4. No data migration needed — `series_sources` starts empty; URLs populate as series are re-scraped

## Open Questions

- None — all decisions resolved during exploration.

## 1. Scrapper — Adapter Protocol & Refactor

- [x] 1.1 Create `scrapper/src/scrapper/adapters/__init__.py` defining `SiteAdapter` Protocol with `get_series_meta`, `list_chapters`, `get_chapter_content`, `download_cover`, context manager methods
- [x] 1.2 Move `scrapper/src/scrapper/client.py` → `scrapper/src/scrapper/adapters/rapid.py`; update imports in `cli.py`; verify `uv run ruff check src/` passes
- [x] 1.3 Add `beautifulsoup4` to `scrapper/pyproject.toml` dependencies

## 2. Scrapper — MadaraClient

- [ ] 2.1 Write tests for `MadaraClient.list_chapters`: mocks a POST to `ajax/chapters/?t=1` returning an HTML fixture with `li.wp-manga-chapter` elements; asserts sorted list with correct `chapter_number` (handles both bare `/chapter-N/` and slug-style `/chapter-N-title/` URLs), `title`, `url`, `access_type: "FREE"`; also tests paginated case (first response has `.pagination`, second has no items)
- [ ] 2.2 Implement `MadaraClient.list_chapters`: POST to `{series_url}ajax/chapters/?t=1`; parse `li.wp-manga-chapter` from response HTML; if `.pagination` present fetch `?t=2`, `?t=3`… until empty; update `_extract_chapter_number` to handle slug-style URLs (leading integer before optional `-title` suffix)
- [x] 2.3 Write tests for `MadaraClient.get_series_meta`: extracts `title`, `synopsis`, `cover_url` from OG tags and Madara selectors; handles missing cover
- [x] 2.4 Implement `MadaraClient.get_series_meta` to make tests green
- [x] 2.5 Write tests for `MadaraClient.get_chapter_content`: joins `<p>` tags with `\n\n`; converts `<em>` → `*`, `<strong>` → `**`; omits empty paragraphs
- [x] 2.6 Implement `MadaraClient.get_chapter_content` to make tests green
- [x] 2.7 Run `uv run ruff check src/` and fix any issues

## 3. Scrapper — CLI: Adapter Routing & --slug Flag

- [x] 3.1 Write tests for URL→adapter routing: RAPID URL → `RapidClient`, `webnoveltranslations.com` URL → `MadaraClient`
- [x] 3.2 Implement `_make_client(url)` adapter factory in `cli.py`; replace direct `RapidClient` instantiation
- [x] 3.3 Write tests for `--slug` flag: JSONL `series` event uses override slug; without flag uses URL-derived slug
- [x] 3.4 Add `--slug` option to `scrape` command in `cli.py`; compute `effective_slug = slug or _slug_from_url(url)`; pass to `_emit` series event and chapter dir
- [x] 3.5 Run `uv run ruff check src/` and full test suite; commit

## 4. Reader — SeriesSource Schema & Migration

- [x] 4.1 Create migration `add_series_sources` with `series_sources` table: `id`, `series_id` (FK → series, cascade delete), `url` (text not null), `last_used_at` (utc_datetime), `inserted_at` (utc_datetime); unique index on `(series_id, url)`
- [x] 4.2 Create `reader/lib/rpd_reader/catalog/series_source.ex` Ecto schema with changeset
- [x] 4.3 Add `has_many(:sources, SeriesSource)` to `Series` schema
- [x] 4.4 Run `mix ecto.migrate` to apply; run `mix precommit`; commit

## 5. Reader — Catalog Functions

- [x] 5.1 Write tests for `Catalog.add_source_url/2`: inserts new URL, updates `last_used_at` on duplicate, returns `{:error, :not_found}` for unknown slug
- [x] 5.2 Implement `Catalog.add_source_url/2` to make tests green
- [x] 5.3 Write tests for `Catalog.list_source_urls/1`: sorted by `last_used_at` desc, empty list for unknown series
- [x] 5.4 Implement `Catalog.list_source_urls/1` to make tests green
- [x] 5.5 Write tests for `list_series/0` `source_urls` field: populated for series with URLs, empty list for series without
- [x] 5.6 Update `list_series/0` and `series_info` type to include `source_urls`; update `build_series_info/2`
- [x] 5.7 Run `mix precommit`; commit

## 6. Reader — ScrapperLive: URL Persistence & Rescrape Events

- [x] 6.1 Write tests for `handle_series` saving source URL: `add_source_url` called with series slug and current scrape URL after `series` JSONL event
- [x] 6.2 Add `scrape_url` to socket assigns (set when Port is opened); call `Catalog.add_source_url/2` in `handle_series/2`
- [x] 6.3 Write tests for `rescrape` event: opens Port with correct URL, `--last N`, and `--slug {slug}` args
- [x] 6.4 Implement `handle_event("rescrape", ...)` in `ScrapperLive`
- [x] 6.5 Write tests for `scrape_with_new_url` event: opens Port with `--slug`; rejects empty URL with error
- [x] 6.6 Implement `handle_event("scrape_with_new_url", ...)` in `ScrapperLive`
- [x] 6.7 Run `mix precommit`; commit

## 7. Reader — ScrapperLive: Series Card UI

- [x] 7.1 Add `expanded_series_slug` assign (initially `nil`) to `mount/3`
- [x] 7.2 Implement `handle_event("toggle_series", %{"slug" => slug}, socket)` to toggle `expanded_series_slug`
- [x] 7.3 Update series card render: clicking card row fires `toggle_series`; shows inline controls when `expanded_series_slug == s.slug`
- [x] 7.4 Render rescrape buttons (one per saved URL, showing domain label) that fire `rescrape` event
- [x] 7.5 Render new-URL input + button that fires `scrape_with_new_url` event
- [x] 7.6 Disable all card controls (rescrape buttons, new-URL input) while `scrape_status == :running`
- [x] 7.7 Write LiveView tests for card expand/collapse toggle, rescrape button presence, new-URL submission
- [x] 7.8 Run `mix precommit`; commit

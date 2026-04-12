# Spec: Web Scraping

## Purpose

Defines the scrapper CLI contract and the LiveView integration that drives it. Covers JSONL output format, incremental scraping via `--last N`, and the Catalog functions that persist scraped data to SQLite.

## Requirements

### Requirement: scrapper scrape emits JSONL to stdout
The `scrapper scrape` command SHALL emit one JSON object per line to stdout. Each line SHALL have a `type` field. Valid types are `log`, `series`, `chapter`, `done`, and `error`. The command SHALL NOT write `.md` files or `meta.json` files to disk. Cover images SHALL still be written to disk.

#### Scenario: Log line emitted for progress messages
- **WHEN** the scrapper is fetching metadata or downloading a chapter
- **THEN** it emits `{"type": "log", "message": "<human-readable text>"}` to stdout

#### Scenario: Series line emitted before any chapter lines
- **WHEN** series metadata is fetched
- **THEN** the scrapper emits `{"type": "series", "slug": "...", "title": "...", "synopsis": "..."}` before any `chapter` lines

#### Scenario: Chapter line emitted per downloaded chapter
- **WHEN** a chapter is successfully downloaded and converted to markdown
- **THEN** the scrapper emits `{"type": "chapter", "number": N, "title": "...", "content": "...", "word_count": N}` where `number` is the chapter's global sequence number and `word_count` is computed by the scrapper

#### Scenario: Done line emitted on success
- **WHEN** all chapters have been processed
- **THEN** the scrapper emits `{"type": "done", "total": N, "new": N, "skipped": N}` and exits with status 0

#### Scenario: Error line emitted on failure
- **WHEN** an unrecoverable error occurs (e.g. network failure, series not found)
- **THEN** the scrapper emits `{"type": "error", "message": "..."}` and exits with a non-zero status

### Requirement: scrapper scrape accepts --last N flag for incremental scraping
The `scrapper scrape` command SHALL accept a `--last N` integer flag. When provided, chapters with `global_number ≤ N` SHALL be skipped without downloading. The scrapper SHALL emit a `log` line for each skipped chapter range. When omitted or `--last 0`, all chapters are downloaded.

#### Scenario: Chapters up to --last are skipped
- **WHEN** `scrapper scrape <url> --last 47` is called and the series has chapters 1–50
- **THEN** chapters 1–47 are skipped and chapters 48–50 are downloaded and emitted as `chapter` lines

#### Scenario: --last 0 downloads all chapters
- **WHEN** `scrapper scrape <url> --last 0` is called
- **THEN** all chapters are downloaded regardless of their number

#### Scenario: Skipped range logged
- **WHEN** chapters are skipped due to --last N
- **THEN** a `log` line is emitted indicating how many chapters were skipped

### Requirement: ScrapperLive parses JSONL and writes chapters to DB
`ScrapperLive` SHALL parse each line received from the Port as JSON. On parse success, it SHALL dispatch by `type`. On parse failure, it SHALL append the raw line to the scrape log. `ScrapperLive` SHALL query `Catalog.last_chapter_number/1` before opening the Port and pass the result as `--last N`.

#### Scenario: Log line appended to scrape log
- **WHEN** a `log` line is received from the Port
- **THEN** its `message` is appended to the scrape log displayed to the user

#### Scenario: Series line triggers upsert
- **WHEN** a `series` line is received
- **THEN** `Catalog.upsert_series/1` is called with the slug, title, and synopsis

#### Scenario: Chapter line triggers DB write without duplicate log entry
- **WHEN** a `chapter` line is received
- **THEN** `Catalog.upsert_scraped_chapter/2` is called with the series and chapter data; the reader SHALL NOT append an additional progress message to the scrape log (the scrapper's own `log` event provides the progress message)

#### Scenario: Non-JSON line falls back to plain log
- **WHEN** a line from the Port cannot be decoded as JSON
- **THEN** the raw line is appended to the scrape log (no crash)

#### Scenario: --last passed from DB state
- **WHEN** ScrapperLive opens the Port for a series that already has chapters in the DB
- **THEN** the `--last N` argument is set to the highest `global_number` for that series

#### Scenario: New series gets --last 0
- **WHEN** ScrapperLive opens the Port for a series with no chapters in the DB
- **THEN** `--last 0` is passed (all chapters fetched)

### Requirement: Catalog.last_chapter_number/1 returns highest global_number
The system SHALL provide `Catalog.last_chapter_number/1` that accepts a series slug and returns the highest `global_number` among that series' chapters, or `0` if no chapters exist.

#### Scenario: Returns max global_number for existing series
- **WHEN** a series has chapters with global_numbers 1 through 47
- **THEN** `Catalog.last_chapter_number/1` returns `47`

#### Scenario: Returns 0 for series with no chapters
- **WHEN** a series has no chapters in the DB
- **THEN** `Catalog.last_chapter_number/1` returns `0`

### Requirement: Catalog.upsert_series/1 inserts or updates scrapper-owned fields
The system SHALL provide `Catalog.upsert_series/1` that accepts a map with `slug`, `title`, and `synopsis`. On conflict with an existing `slug`, it SHALL update only `title`, `synopsis`, and `updated_at`. It SHALL NOT overwrite `format`, `pdf_processor`, or `source`.

#### Scenario: New series is inserted
- **WHEN** `upsert_series/1` is called with a slug that does not exist
- **THEN** a new series row is created with `source = "scraped"` and `format = "flat"`

#### Scenario: Existing series title and synopsis updated
- **WHEN** `upsert_series/1` is called with a slug that already exists
- **THEN** `title` and `synopsis` are updated; `format` and `pdf_processor` are unchanged

### Requirement: Catalog.upsert_scraped_chapter/2 inserts or updates a scraped chapter
The system SHALL provide `Catalog.upsert_scraped_chapter/2` that accepts a `Series` struct and a map with `number`, `title`, `content`, and `word_count`. It SHALL render `content_html` via Earmark, set `source = "scraped"`, set `volume_id = nil`, and upsert on `(series_id, global_number)`. When Earmark returns warnings or errors, the function SHALL use the partial HTML output and log the issues via `Logger.warning`. The function SHALL NOT crash when Earmark encounters malformed HTML-like sequences in the markdown.

#### Scenario: New chapter inserted with rendered HTML
- **WHEN** `upsert_scraped_chapter/2` is called with a chapter not yet in the DB
- **THEN** a chapter row is created with `content`, `content_html` (Earmark output), `word_count`, `source = "scraped"`, and `volume_id = nil`

#### Scenario: Existing chapter updated
- **WHEN** `upsert_scraped_chapter/2` is called with a global_number already in the DB for that series
- **THEN** `title`, `content`, `content_html`, and `word_count` are updated in place

#### Scenario: Earmark errors do not crash the function
- **WHEN** `Earmark.as_html/1` returns `{:error, partial_html, errors}` for the chapter content
- **THEN** `upsert_scraped_chapter/2` uses the partial HTML, logs a warning via `Logger.warning`, and returns `{:ok, chapter}` as normal

### Requirement: Madara adapter preserves angle-bracket text in extracted content
The Madara adapter's `_convert_inline` function SHALL escape `<` and `>` characters in `NavigableString` content to `&lt;` and `&gt;` respectively. This ensures that character-name notations decoded from HTML entities (e.g. `&lt;Gluttony&gt;` → `<Gluttony>`) are preserved as visible text in the reader rather than being silently consumed as HTML tags by the Earmark renderer.

#### Scenario: Angle-bracket character name preserved in extracted markdown
- **WHEN** a chapter paragraph on the source site contains `&lt;Gluttony&gt;` (HTML entity form)
- **THEN** the scrapper emits the text `&lt;Gluttony&gt;` in the `content` field of the chapter JSONL event, and the reader displays `<Gluttony>` visually

#### Scenario: Angle-bracket at paragraph start does not crash Earmark
- **WHEN** a chapter paragraph begins with `<CharacterName>` after decoding
- **THEN** Earmark receives `&lt;CharacterName&gt;` and returns `{:ok, html, []}` with no warnings

### Requirement: Madara `list` command uses correct adapter
The `scrapper list <url>` command SHALL use the same adapter-selection logic as `scrapper scrape <url>`. For `webnoveltranslations.com` URLs it SHALL instantiate `MadaraClient`; for other URLs it SHALL instantiate `RapidClient`.

#### Scenario: list command works for Madara URL
- **WHEN** `scrapper list https://webnoveltranslations.com/novel/<slug>/` is called
- **THEN** the command uses `MadaraClient`, lists chapters, and exits without error

#### Scenario: list command still works for RAPID URL
- **WHEN** `scrapper list <rapid-url>` is called
- **THEN** the command uses `RapidClient` as before

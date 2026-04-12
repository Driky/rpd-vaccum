## MODIFIED Requirements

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

## ADDED Requirements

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

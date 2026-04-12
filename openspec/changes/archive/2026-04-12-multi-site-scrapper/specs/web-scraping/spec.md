## MODIFIED Requirements

### Requirement: scrapper scrape accepts --last N flag for incremental scraping
The `scrapper scrape` command SHALL accept a `--last N` integer flag. When provided, chapters with `chapter_number ≤ N` SHALL be skipped without downloading. The scrapper SHALL emit a `log` line for each skipped chapter range. When omitted or `--last 0`, all chapters are downloaded. (The filtering criterion is `chapter_number` as reported by the adapter — `global_number` for RAPID, URL-extracted number for Madara.)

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
`ScrapperLive` SHALL parse each line received from the Port as JSON. On parse success, it SHALL dispatch by `type`. On parse failure, it SHALL append the raw line to the scrape log. `ScrapperLive` SHALL query `Catalog.last_chapter_number/1` before opening the Port and pass the result as `--last N`. When opening the Port for a scrape triggered from a series card (rescrape or new-URL), `ScrapperLive` SHALL also pass `--slug {series.slug}`.

#### Scenario: Log line appended to scrape log
- **WHEN** a `log` line is received from the Port
- **THEN** its `message` is appended to the scrape log displayed to the user

#### Scenario: Series line triggers upsert
- **WHEN** a `series` line is received
- **THEN** `Catalog.upsert_series/1` is called with the slug, title, and synopsis

#### Scenario: Chapter line triggers DB write and log entry
- **WHEN** a `chapter` line is received
- **THEN** `Catalog.upsert_scraped_chapter/2` is called with the series and chapter data, and a progress message is appended to the scrape log

#### Scenario: Non-JSON line falls back to plain log
- **WHEN** a line from the Port cannot be decoded as JSON
- **THEN** the raw line is appended to the scrape log (no crash)

#### Scenario: --last passed from DB state
- **WHEN** ScrapperLive opens the Port for a series that already has chapters in the DB
- **THEN** the `--last N` argument is set to the highest `global_number` for that series

#### Scenario: New series gets --last 0
- **WHEN** ScrapperLive opens the Port for a series with no chapters in the DB
- **THEN** `--last 0` is passed (all chapters fetched)

#### Scenario: Series card scrape passes --slug
- **WHEN** ScrapperLive opens the Port from a series card rescrape or new-URL trigger for a series with slug `my-series`
- **THEN** `--slug my-series` is included in the Port arguments

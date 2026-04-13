## REMOVED Requirements

### Requirement: scrapper scrape emits JSONL to stdout
**Reason:** The Python scrapper CLI is retired. Scraping is now handled entirely by Elixir
Oban workers within the reader application. There is no external process and no JSONL
protocol.
**Migration:** Use `ScrapeSeriesPage` Oban worker (see `job-based-scrapping` spec).

### Requirement: scrapper scrape accepts --last N flag for incremental scraping
**Reason:** Incremental scraping is now handled internally by the `FetchChapterList` /
`SpawnChapterFetch` pipeline: chapters with existing `scrape_raw_results` rows are
automatically skipped. No CLI flag is needed.
**Migration:** Re-scraping a series via `ScrapperLive` automatically skips already-fetched
chapters.

### Requirement: ScrapperLive parses JSONL and writes chapters to DB
**Reason:** ScrapperLive no longer opens a Port or parses JSONL. It dispatches Oban jobs
and subscribes to PubSub for live feedback.
**Migration:** See MODIFIED requirement below.

### Requirement: Madara adapter preserves angle-bracket text in extracted content
**Reason:** This requirement moves to the `elixir-site-adapters` spec as part of the
Elixir `MadaraAdapter.parse_chapter_content/1` behaviour.
**Migration:** See `elixir-site-adapters` spec, MadaraAdapter requirements.

### Requirement: Madara list command uses correct adapter
**Reason:** The `scrapper list` CLI command is retired with the Python scrapper.
**Migration:** Use the `AdapterRegistry.for_url/1` function directly; adapter selection
is tested in `elixir-site-adapters` spec.

## MODIFIED Requirements

### Requirement: ScrapperLive dispatches Oban jobs and streams live feedback
`ScrapperLive` SHALL dispatch scraping by inserting a `ScrapeSeriesPage` Oban job (via
`Oban.insert/1`) rather than opening an OS port. Before inserting, it SHALL resolve the
series slug from the URL and pass it as the slug override. Once inserted, `ScrapperLive`
SHALL subscribe to `"scrape:job:#{coordinator_job_id}"` on PubSub and append received
`{:scrape_log, _, %{message: m}}` events to the scrape log displayed to the user. It SHALL
update the displayed job state on `{:job_state, _, state}` events.

#### Scenario: Scrape form dispatches ScrapeSeriesPage job
- **WHEN** a user submits the scrape form with a valid URL
- **THEN** an Oban job of type `ScrapeSeriesPage` is inserted and its id is stored in
  socket assigns

#### Scenario: Log events from PubSub appended to UI log
- **WHEN** a child job broadcasts a `{:scrape_log, job_id, %{message: "fetching chapter 1"}}`
  PubSub event
- **THEN** "fetching chapter 1" appears in the ScrapperLive log panel

#### Scenario: Page reload reconnects to in-progress job
- **WHEN** a user reloads ScrapperLive while a ScrapeSeriesPage job is executing
- **THEN** the live view loads the existing log lines from `scrape_job_logs` for that job
  and continues streaming new events

### Requirement: Catalog.upsert_series/1 inserts or updates scrapper-owned fields
The system SHALL provide `Catalog.upsert_series/1` that accepts a map with `slug`, `title`,
`synopsis`, and optionally `cover_filename`. On conflict with an existing `slug`, it SHALL
update only `title`, `synopsis`, `cover_filename`, and `updated_at`. It SHALL NOT overwrite
`format`, `pdf_processor`, or `source`.

#### Scenario: New series is inserted
- **WHEN** `upsert_series/1` is called with a slug that does not exist
- **THEN** a new series row is created with `source = "scraped"` and `format = "flat"`

#### Scenario: Existing series title and synopsis updated
- **WHEN** `upsert_series/1` is called with a slug that already exists
- **THEN** `title` and `synopsis` are updated; `format` and `pdf_processor` are unchanged

### Requirement: Catalog.upsert_scraped_chapter/2 inserts or updates a scraped chapter
The system SHALL provide `Catalog.upsert_scraped_chapter/2` that accepts a `Series` struct
and a map with `number`, `title`, `content`, and `word_count`. It SHALL render `content_html`
via Earmark, set `source = "scraped"`, set `volume_id = nil`, and upsert on
`(series_id, global_number)`. When Earmark returns warnings or errors, the function SHALL
use the partial HTML and log via `Logger.warning`. It SHALL NOT crash on malformed content.

#### Scenario: New chapter inserted with rendered HTML
- **WHEN** `upsert_scraped_chapter/2` is called with a chapter not yet in the DB
- **THEN** a chapter row is created with `content`, `content_html`, `word_count`,
  `source = "scraped"`, and `volume_id = nil`

#### Scenario: Existing chapter updated
- **WHEN** `upsert_scraped_chapter/2` is called with a global_number already in the DB
- **THEN** `title`, `content`, `content_html`, and `word_count` are updated in place

#### Scenario: Earmark errors do not crash the function
- **WHEN** `Earmark.as_html/1` returns `{:error, partial_html, errors}`
- **THEN** the partial HTML is used, a warning is logged, and `{:ok, chapter}` is returned

### Requirement: Catalog.last_chapter_number/1 returns highest global_number
The system SHALL provide `Catalog.last_chapter_number/1` that accepts a series slug and
returns the highest `global_number` among that series' chapters, or `0` if none exist.

#### Scenario: Returns max global_number for existing series
- **WHEN** a series has chapters with global_numbers 1 through 47
- **THEN** `Catalog.last_chapter_number/1` returns `47`

#### Scenario: Returns 0 for series with no chapters
- **WHEN** a series has no chapters in the DB
- **THEN** `Catalog.last_chapter_number/1` returns `0`

## ADDED Requirements

### Requirement: Series cards display raw data health with fetch-missing action
Each series card in `ScrapperLive` SHALL display the count of chapters without a
corresponding `scrape_raw_results` row. If any chapters lack raw data, a **Fetch missing
raw** button SHALL be shown. Clicking it SHALL enqueue `FetchChapterContent` jobs only for
chapters missing raw data (chapters with existing raw data are skipped). It SHALL NOT
re-parse or overwrite existing chapter content.

#### Scenario: Health count shown when chapters lack raw data
- **WHEN** a series has 142 chapters and 44 have no `scrape_raw_results` row
- **THEN** the series card displays "44 chapters without raw data"

#### Scenario: Fetch missing raw enqueues only missing chapters
- **WHEN** the user clicks "Fetch missing raw" for a series with 44 chapters lacking raw data
- **THEN** exactly 44 `FetchChapterContent` jobs are enqueued; no jobs for the 98 already-fetched chapters

#### Scenario: No health indicator when all chapters have raw data
- **WHEN** all chapters for a series have `scrape_raw_results` rows
- **THEN** no "without raw data" count or "Fetch missing raw" button is shown

### Requirement: Re-parse action disabled when no raw data exists
In `ScrapperLive` series card controls and any future per-chapter management UI, the
"Re-parse" action SHALL be disabled (not hidden) with a tooltip when no
`scrape_raw_results` row exists for the chapter. It SHALL be enabled only when raw data
is present.

#### Scenario: Re-parse disabled for chapter without raw data
- **WHEN** a chapter has content in the DB but no `scrape_raw_results` row (e.g. migrated from SQLite)
- **THEN** the re-parse button/control is rendered in a disabled state with tooltip
  "No raw data — re-fetch required"

#### Scenario: Re-parse enabled when raw data present
- **WHEN** a chapter has a `scrape_raw_results` row
- **THEN** the re-parse control is enabled

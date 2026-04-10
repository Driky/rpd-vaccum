## ADDED Requirements

### Requirement: Catalog.add_source_url/2 persists a source URL for a series
The system SHALL provide `Catalog.add_source_url/2` accepting a series slug and a URL string. It SHALL upsert into `series_sources` on `(series_id, url)`: insert if new, update `last_used_at` if already present. It SHALL return `{:ok, source}` on success or `{:error, changeset}` on failure. It SHALL be a no-op (return `{:error, :not_found}`) if the series slug does not exist.

#### Scenario: New URL inserted for series
- **WHEN** `add_source_url("my-series", "https://site.com/novel/my-series/")` is called and no source URL exists for that series
- **THEN** a new `series_sources` row is created with the given URL and a non-null `last_used_at`

#### Scenario: Existing URL updates last_used_at
- **WHEN** `add_source_url` is called with a URL already in `series_sources` for that series
- **THEN** the existing row's `last_used_at` is updated; no duplicate row is created

#### Scenario: Unknown series returns error
- **WHEN** `add_source_url` is called with a slug that has no corresponding series
- **THEN** it returns `{:error, :not_found}`

### Requirement: Catalog.list_source_urls/1 returns all source URLs for a series
The system SHALL provide `Catalog.list_source_urls/1` accepting a series slug and returning a list of maps `%{url: String.t(), last_used_at: DateTime.t() | nil}` sorted by `last_used_at` descending (most recently used first). Returns `[]` if the series has no source URLs or does not exist.

#### Scenario: Returns URLs sorted by last_used_at
- **WHEN** a series has two source URLs with different `last_used_at` values
- **THEN** the more recently used URL appears first

#### Scenario: Returns empty list for series with no source URLs
- **WHEN** a series exists but has no rows in `series_sources`
- **THEN** `list_source_urls` returns `[]`

### Requirement: list_series includes source_urls per series
`Catalog.list_series/0` SHALL include a `source_urls` key in each `series_info` map. Its value SHALL be the list returned by `list_source_urls/1` for that series.

#### Scenario: series_info includes source_urls
- **WHEN** `list_series/0` is called and a series has one saved source URL
- **THEN** the returned map for that series contains `source_urls: [%{url: "...", last_used_at: ...}]`

#### Scenario: series_info source_urls is empty for series with no URLs
- **WHEN** a series has no saved source URLs
- **THEN** `source_urls` in its `series_info` map is `[]`

### Requirement: ScrapperLive saves source URL on successful series event
`ScrapperLive` SHALL call `Catalog.add_source_url/2` with the series slug and the URL used to trigger the scrape when a `{"type":"series"}` JSONL event is received. This applies for all scrape triggers: top form, rescrape button, and new-URL input.

#### Scenario: Source URL saved after top-form scrape
- **WHEN** a user submits a URL via the top form and the scrapper emits a `series` event
- **THEN** the URL is persisted via `add_source_url`

#### Scenario: Source URL saved after rescrape
- **WHEN** a user clicks a rescrape button on a series card and the scrapper emits a `series` event
- **THEN** the URL used for the rescrape updates `last_used_at` in `series_sources`

### Requirement: ScrapperLive series cards display saved source URLs as rescrape buttons
Each series card in `ScrapperLive` SHALL display one rescrape button per saved source URL when the card is expanded. Each button SHALL show a short domain label (e.g. `rapd.io`, `webnoveltranslations.com`) and trigger a rescrape using that URL with `--slug {series.slug}` and `--last {last_chapter_number}`.

#### Scenario: Card with one saved URL shows one rescrape button
- **WHEN** a series has exactly one entry in `source_urls`
- **THEN** the expanded series card shows one rescrape button labelled with the URL's domain

#### Scenario: Rescrape uses --slug override
- **WHEN** a rescrape button is clicked for a series with slug `my-series`
- **THEN** the scrapper is invoked with `--slug my-series` in addition to `--last N`

### Requirement: ScrapperLive series cards accept a new URL for an existing series
Each expanded series card SHALL include a text input and submit button for entering a new source URL. On submit, the URL SHALL be validated (non-empty, starts with `https://`), then a scrape SHALL be triggered with `--slug {series.slug}` and `--last {last_chapter_number}`. The URL is saved via `add_source_url` when the `series` JSONL event is received (same as other triggers).

#### Scenario: New URL triggers scrape with --slug override
- **WHEN** a user enters a new URL on a series card and submits
- **THEN** the scrapper is invoked with the new URL and `--slug {series.slug}`

#### Scenario: Empty URL is rejected
- **WHEN** a user submits an empty new-URL input on a series card
- **THEN** no scrape is triggered and an error message is shown

#### Scenario: Card is expanded by clicking the series row
- **WHEN** a user clicks on a series card row
- **THEN** the inline controls (rescrape buttons and new-URL input) toggle visible/hidden

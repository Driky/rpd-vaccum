# Spec: Series Genre Metadata

## Purpose

Defines genre storage and association for scraped series. Covers the `genres` and `series_genres` database tables, adapter-level genre extraction in `parse_series_meta`, the `StoreSeriesMeta` worker's genre reconciliation logic, and display of genre tags on series cards.

## Requirements

### Requirement: genres and series_genres tables store N:N genre relationship
The system SHALL maintain a `genres` table with columns: `id` (bigserial), `name` (text,
unique, not null), `slug` (text, unique, not null), `inserted_at`, `updated_at`. The system
SHALL maintain a `series_genres` join table with columns: `series_id` (FK → series, cascade
delete), `genre_id` (FK → genres, cascade delete), primary key `(series_id, genre_id)`.
Genre names SHALL be normalised to title-case on insert. Genre slugs SHALL be derived from
the name (lowercase, spaces replaced with hyphens).

#### Scenario: Genre inserted with normalised name and slug
- **WHEN** a genre with name `"action"` is inserted
- **THEN** the stored name is `"Action"` and slug is `"action"`

#### Scenario: Genre insert is idempotent
- **WHEN** the same genre name is inserted twice
- **THEN** no duplicate row is created; the existing row is returned

#### Scenario: series_genres join enforces uniqueness
- **WHEN** the same (series_id, genre_id) pair is inserted twice
- **THEN** the second insert is a no-op (upsert on conflict do nothing)

### Requirement: ParseSeriesMeta extracts genres from series metadata
The system SHALL update `RpdReader.Scrapper.Adapters.Rapid.parse_series_meta/1` and
`RpdReader.Scrapper.Adapters.Madara.parse_series_meta/1` to include a `genres` key in the
returned map. The value SHALL be a list of genre name strings extracted from the series
page. If no genres are found, it SHALL return an empty list. If the site does not surface
genre information, the adapter SHALL return `genres: []`.

#### Scenario: RAPID adapter extracts genres list
- **WHEN** `Rapid.parse_series_meta/1` is called with a series page that lists genres
  "Action", "Fantasy", "Adventure"
- **THEN** it returns `{:ok, %{..., genres: ["Action", "Fantasy", "Adventure"]}}`

#### Scenario: Madara adapter extracts genres list
- **WHEN** `Madara.parse_series_meta/1` is called with a series page listing genres in
  `.genres-content a` elements
- **THEN** it returns `{:ok, %{..., genres: ["Action", "Romance"]}}`

#### Scenario: No genres returns empty list
- **WHEN** the series page contains no genre information
- **THEN** `parse_series_meta/1` returns `{:ok, %{..., genres: []}}`

### Requirement: StoreSeriesMeta upserts genres and updates series_genres
The `StoreSeriesMeta` Oban worker SHALL, after upserting the series row, upsert each genre
in the `parsed_data.genres` list (insert if new, skip if existing), then reconcile
`series_genres`: insert new (series, genre) pairs and remove pairs no longer in the list.

#### Scenario: New genres added to series
- **WHEN** StoreSeriesMeta runs for a series that previously had no genres, with
  `parsed_data.genres = ["Action", "Fantasy"]`
- **THEN** both genres exist in `genres` and two rows exist in `series_genres` for the series

#### Scenario: Removed genre unlinked from series
- **WHEN** StoreSeriesMeta runs for a series that had genres ["Action", "Fantasy"] and the
  new parsed data contains only ["Action"]
- **THEN** the "Fantasy" link in `series_genres` is deleted; the genre row itself remains

#### Scenario: genres table not polluted with orphaned rows
- **WHEN** a genre is removed from a series but still linked to other series
- **THEN** the genre row is NOT deleted from `genres`

### Requirement: Series cards display genre tags
`ScrapperLive` and `SeriesLive` series cards SHALL display genre tags for each series.
Tags are read from the preloaded `series_genres` association. If a series has no genres,
no genre section is shown.

#### Scenario: Genre tags rendered on series card
- **WHEN** a series has genres ["Action", "Fantasy"]
- **THEN** the series card displays two genre tags with those labels

#### Scenario: No genre section for series without genres
- **WHEN** a series has no entries in `series_genres`
- **THEN** no genre section or empty list is rendered on the series card

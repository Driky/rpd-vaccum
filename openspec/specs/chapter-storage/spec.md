# Spec: Chapter Storage

## Purpose

Defines how series, volumes, and chapters are persisted in SQLite, replacing the previous filesystem-only approach. Covers schema, Catalog API contracts, and the seed task that populates the database from existing markdown files.

## Requirements

### Requirement: Series are stored in SQLite
The system SHALL store series data in a `series` database table with columns: `id`, `slug` (unique), `title`, `format` ("flat" or "volumed"), `synopsis`, `source` ("scraped" or "manual"), `pdf_processor` (nullable string), `inserted_at`, `updated_at`.

#### Scenario: List series from DB
- **WHEN** `Catalog.list_series/0` is called
- **THEN** it returns all series rows ordered alphabetically by slug, each as a map matching the existing `series_info` type shape

#### Scenario: Slug uniqueness enforced
- **WHEN** a series is inserted with a slug that already exists
- **THEN** the insertion returns an error changeset

### Requirement: Volumes are stored in SQLite
The system SHALL store volume data in a `volumes` database table with columns: `id`, `series_id` (FK → series), `number`, `title`, `inserted_at`, `updated_at`. Volumes only exist for series with `format = "volumed"`.

#### Scenario: Volume belongs to series
- **WHEN** a volume is created for a series
- **THEN** it is associated via `series_id` FK and the FK is enforced with cascade delete

### Requirement: Chapters are stored in SQLite
The system SHALL store chapter data in a `chapters` database table with columns: `id`, `series_id` (FK → series), `volume_id` (nullable FK → volumes), `global_number` (unique within series), `volume_number` (nullable), `title`, `content` (markdown), `content_html` (pre-rendered HTML), `word_count`, `source` ("scraped", "pdf", or "manual"), `inserted_at`, `updated_at`.

#### Scenario: Fetch chapter by global number
- **WHEN** `Catalog.get_chapter/2` is called with a series slug and global number
- **THEN** it returns a map with `number`, `title`, and `html` fields (matching the existing return type)

#### Scenario: Chapter not found
- **WHEN** `Catalog.get_chapter/2` is called with a non-existent global number
- **THEN** it returns `nil`

#### Scenario: List chapter summaries
- **WHEN** `Catalog.list_chapters/1` is called with a series slug
- **THEN** it returns a list of maps with `number` and `title`, ordered by `global_number` ascending

#### Scenario: Global number unique within series
- **WHEN** a chapter is inserted with a global_number that already exists for the same series
- **THEN** the insertion returns an error

### Requirement: `read_chapters` references series by ID
The `read_chapters` table SHALL be updated so that `series_slug` (string) is replaced by `series_id` (integer FK → series) and `chapter_number` is renamed to `global_number`. Existing rows SHALL be migrated by matching on `series.slug`.

#### Scenario: Read progress preserved after migration
- **WHEN** the migration runs on a database with existing `read_chapters` rows
- **THEN** all rows are preserved with `series_id` correctly set from the former `series_slug` value

#### Scenario: Read progress cascade delete
- **WHEN** a series is deleted
- **THEN** all associated `read_chapters` rows are deleted via cascade

### Requirement: Seed task populates DB from filesystem
The system SHALL provide a `mix rpd.seed_from_files` Mix task that reads all `chapters/{slug}/*.md` and `meta.json` files and upserts corresponding `series` and `chapters` rows. `content_html` SHALL be pre-rendered via Earmark. The task SHALL be idempotent. The task SHALL NOT be called automatically on startup; it is available solely as a manual bootstrap and disaster-recovery tool.

#### Scenario: Seed creates series and chapters
- **WHEN** `mix rpd.seed_from_files` is run against a populated `chapters/` directory
- **THEN** a `series` row is created for each slug directory and a `chapters` row is created for each `.md` file

#### Scenario: Seed is idempotent
- **WHEN** `mix rpd.seed_from_files` is run twice
- **THEN** no duplicate rows are created; existing rows are updated in place

#### Scenario: Seed preserves meta.json overrides
- **WHEN** a `meta.json` contains `title_override` or `synopsis_override`
- **THEN** the seeded `series` row uses the override values for `title` and `synopsis`

#### Scenario: Seed not called on service startup
- **WHEN** the service starts (systemd ExecStart or ExecStartPre)
- **THEN** only database migrations are run automatically; `SeedFromFiles` is NOT invoked

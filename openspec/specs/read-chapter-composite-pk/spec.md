## Purpose

The `read_chapters` table tracks which chapters a user has read. It uses a
composite primary key `(user_id, chapter_id)` — no surrogate `id` column, no
sequence — to prevent sequence-desync errors after database restores or bulk
imports.

## Requirements

### Requirement: read_chapters uses composite primary key
The `read_chapters` table SHALL have no surrogate `id` column. The composite
`(user_id, chapter_id)` SHALL be the primary key. No sequence SHALL exist for
this table.

#### Scenario: Marking a new chapter read succeeds
- **WHEN** `Reading.mark_read(user_id, chapter_id)` is called for a pair that
  does not yet exist
- **THEN** a row is inserted with the correct `user_id`, `chapter_id`, and
  `read_at` values

#### Scenario: Marking an already-read chapter is idempotent
- **WHEN** `Reading.mark_read(user_id, chapter_id)` is called for a pair that
  already exists
- **THEN** no error is raised and no duplicate row is created

#### Scenario: Schema has no id column
- **WHEN** the `read_chapters` table schema is inspected
- **THEN** no `id` column exists and the primary key is `(user_id, chapter_id)`

#### Scenario: mark_read is immune to sequence desync
- **WHEN** no PostgreSQL sequence exists for `read_chapters`
- **THEN** `Reading.mark_read/2` succeeds without any sequence-related error
  regardless of how the database was restored or populated

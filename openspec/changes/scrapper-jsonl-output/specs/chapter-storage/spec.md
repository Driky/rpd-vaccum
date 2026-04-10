## MODIFIED Requirements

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

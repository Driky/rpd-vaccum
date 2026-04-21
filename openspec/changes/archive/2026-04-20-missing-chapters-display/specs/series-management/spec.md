## ADDED Requirements

### Requirement: Series management card displays missing chapter count badge
When a series has `missing_chapter_count > 0`, the series management card SHALL render a
red-backed badge showing "X missing chapter(s)" alongside the existing yellow "X chapters
without raw data" badge. The badge SHALL not be shown when `missing_chapter_count == 0`.

#### Scenario: Badge shown when gaps exist
- **WHEN** a series has `missing_chapter_count > 0`
- **THEN** the series management card displays a red-backed "X missing chapter(s)" badge

#### Scenario: Badge hidden when no gaps
- **WHEN** a series has `missing_chapter_count == 0`
- **THEN** no red missing-chapter badge is rendered on the management card

#### Scenario: Both badges can appear simultaneously
- **WHEN** a series has both `missing_raw_count > 0` and `missing_chapter_count > 0`
- **THEN** both the yellow raw badge and the red missing-chapter badge are shown

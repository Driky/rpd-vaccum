# Spec: Missing Chapters Display

## Purpose

Defines backend gap detection for chapter sequences and the display of missing chapter
placeholders on the series show page. A "gap" is any integer in the range
`[min_global_number, max_global_number]` that has no corresponding row in the `chapters`
table for a flat series.

## Requirements

### Requirement: series_info carries missing_chapter_count
The `series_info` map returned by `Catalog.list_series/0` and `Catalog.get_series_meta/1`
SHALL include a `missing_chapter_count` field (non-negative integer). For flat series it
SHALL equal the count of integers in the range `[min(global_number), max(global_number)]`
that have no row in the `chapters` table. For volumed series it SHALL be 0. If the series
has zero or one chapter, `missing_chapter_count` SHALL be 0.

#### Scenario: Flat series with a gap
- **WHEN** a flat series has chapters with global_numbers 1, 2, 3, 5, 6
- **THEN** `series_info.missing_chapter_count` equals 1

#### Scenario: Flat series with no gap
- **WHEN** a flat series has chapters with global_numbers 1, 2, 3, 4, 5
- **THEN** `series_info.missing_chapter_count` equals 0

#### Scenario: Volumed series always reports zero
- **WHEN** a volumed series has chapters regardless of numbering
- **THEN** `series_info.missing_chapter_count` equals 0

#### Scenario: Series with zero or one chapter
- **WHEN** a flat series has zero or one chapter
- **THEN** `series_info.missing_chapter_count` equals 0

### Requirement: Catalog exposes list_chapters_with_gaps/1
`Catalog.list_chapters_with_gaps/1` SHALL accept a series slug and return an ordered list
that interleaves real chapter maps with gap placeholder maps. Real chapter maps SHALL have
the shape `%{id, number, title, volume_number}` (same as `list_chapters/1`). Gap
placeholder maps SHALL have the shape `%{missing: true, number: N}`. For volumed series or
series with no chapters, it SHALL return the same result as `list_chapters/1` (no
placeholders). The combined list SHALL be sorted by number ascending.

#### Scenario: Flat series with a gap returns placeholder for missing number
- **WHEN** `list_chapters_with_gaps/1` is called for a flat series with global_numbers 1, 2, 4
- **THEN** the returned list contains a real chapter for 1, a real chapter for 2, a placeholder `%{missing: true, number: 3}`, and a real chapter for 4 — in that order

#### Scenario: Flat series with no gaps returns same as list_chapters
- **WHEN** `list_chapters_with_gaps/1` is called for a flat series with no gaps
- **THEN** the returned list equals `list_chapters/1` for the same slug (no placeholder maps)

#### Scenario: Volumed series returns same as list_chapters
- **WHEN** `list_chapters_with_gaps/1` is called for a volumed series
- **THEN** the returned list equals `list_chapters/1` for the same slug

### Requirement: Series show page renders placeholder rows for missing chapters
`SeriesShowLive` SHALL use `Catalog.list_chapters_with_gaps/1` instead of
`Catalog.list_chapters/1`. For each placeholder in the result list, the page SHALL render
a non-interactable row that: displays the chapter number, shows a "Missing" label or similar
indicator, has no navigation link, has no read-toggle button. Placeholder rows SHALL be
visible to all authenticated users (not admin-only).

#### Scenario: Placeholder row is non-interactable
- **WHEN** a user views a series page that contains a gap at chapter 42
- **THEN** a row for chapter 42 is displayed with no clickable link and no read toggle

#### Scenario: Placeholder row is visible to non-admin users
- **WHEN** a non-admin user views a series page with a missing chapter
- **THEN** the placeholder row is still displayed (not hidden)

#### Scenario: Real chapters before and after a gap remain navigable
- **WHEN** a series page shows chapters 41, [42 missing], 43
- **THEN** chapters 41 and 43 are still rendered as interactive links

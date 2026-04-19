# Spec: Chapter Range Notation

## Purpose

Defines `RpdReader.Scrapper.ChapterRange` — a pure parser that converts human-readable chapter range strings into sorted lists of chapter numbers.

## Requirements

### Requirement: parse/1 returns sorted deduplicated list for valid input
`ChapterRange.parse/1` SHALL accept a string of comma-separated terms (single numbers or `N-M` ranges), return `{:ok, list}` where list is sorted ascending with duplicates removed. Whitespace around commas and numbers SHALL be ignored. Single-element ranges (`3-3`) SHALL be valid.

#### Scenario: Simple range
- **WHEN** `parse("1-4")` is called
- **THEN** returns `{:ok, [1, 2, 3, 4]}`

#### Scenario: Mixed terms
- **WHEN** `parse("1-4, 6, 9-13")` is called
- **THEN** returns `{:ok, [1, 2, 3, 4, 6, 9, 10, 11, 12, 13]}`

#### Scenario: Duplicates deduplicated
- **WHEN** `parse("1-3, 2-4")` is called
- **THEN** returns `{:ok, [1, 2, 3, 4]}`

#### Scenario: Whitespace ignored
- **WHEN** `parse("  1 - 3 , 5  ")` is called
- **THEN** returns `{:ok, [1, 2, 3, 5]}`

#### Scenario: Single-element range valid
- **WHEN** `parse("5-5")` is called
- **THEN** returns `{:ok, [5]}`

### Requirement: parse/1 returns error for invalid input
`ChapterRange.parse/1` SHALL return `{:error, reason}` for: empty string, non-integer terms, reversed ranges, zero or negative numbers, malformed range expressions.

#### Scenario: Empty string
- **WHEN** `parse("")` is called
- **THEN** returns `{:error, _}` (empty range)

#### Scenario: Non-integer term
- **WHEN** `parse("abc")` is called
- **THEN** returns `{:error, _}`

#### Scenario: Reversed range
- **WHEN** `parse("5-3")` is called
- **THEN** returns `{:error, _}` (reversed range not auto-corrected)

#### Scenario: Zero or negative number
- **WHEN** `parse("0-3")` is called
- **THEN** returns `{:error, _}`

### Requirement: parse/2 enforces a max cap
`ChapterRange.parse/2` SHALL accept a `max:` keyword option. If any resolved chapter number exceeds `max`, it SHALL return `{:error, reason}` including the offending number and the cap value. Numbers equal to `max` SHALL be accepted.

#### Scenario: Number within cap accepted
- **WHEN** `parse("1-5", max: 10)` is called
- **THEN** returns `{:ok, [1, 2, 3, 4, 5]}`

#### Scenario: Number equal to cap accepted
- **WHEN** `parse("10", max: 10)` is called
- **THEN** returns `{:ok, [10]}`

#### Scenario: Number exceeding cap rejected
- **WHEN** `parse("1-12", max: 10)` is called
- **THEN** returns `{:error, reason}` mentioning chapter 11 (or 12) and max 10

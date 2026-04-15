# Spec: Catalog Volume Lookup

## Purpose

Defines the `Catalog.get_volume_by!/2` function for looking up a volume by series and number.

## Requirements

### Requirement: Catalog exposes get_volume_by! for lookup by series and number
`Catalog.get_volume_by!(series_id, vol_number)` SHALL fetch the `Volume` record matching the given `series_id` and `number`.
If no record exists it SHALL raise `Ecto.NoResultsError`.

#### Scenario: Volume found
- **WHEN** `Catalog.get_volume_by!(series_id, vol_number)` is called with a matching series_id and number
- **THEN** it returns the `%Volume{}` struct for that combination

#### Scenario: Volume not found raises
- **WHEN** `Catalog.get_volume_by!(series_id, vol_number)` is called with a combination that does not exist
- **THEN** it raises `Ecto.NoResultsError`

# Spec: Catalog Series Lookup

## Purpose

Defines the `Catalog.get_series!/1` function for looking up a series by primary key.

## Requirements

### Requirement: Catalog exposes get_series! for lookup by primary key
`Catalog.get_series!(id)` SHALL fetch the `Series` record whose primary key matches `id`.
If no record exists it SHALL raise `Ecto.NoResultsError`.

#### Scenario: Series found
- **WHEN** `Catalog.get_series!(id)` is called with the id of an existing series
- **THEN** it returns the `%Series{}` struct for that id

#### Scenario: Series not found raises
- **WHEN** `Catalog.get_series!(id)` is called with an id that does not exist
- **THEN** it raises `Ecto.NoResultsError`

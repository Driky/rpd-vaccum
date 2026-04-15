## Context

The `Catalog` context module is the intended public API for all database access in `RpdReader`. LiveViews are expected to go through `Catalog` rather than calling `Repo` directly.

Currently two LiveViews violate this boundary:
- `PdfImportLive` calls `Repo.get!(Series, series_id)` and `Repo.get_by(Volume, ...)` directly (lines ~33, ~64)
- `SeriesManagementLive` calls `Repo.get!(Series, id)` directly (line ~88)

Both also hold `alias RpdReader.Repo`, exposing the persistence layer to the web layer.

## Goals / Non-Goals

**Goals:**
- Add `Catalog.get_series!(id)` — fetch a series by primary key, raise `Ecto.NoResultsError` if absent
- Add `Catalog.get_volume_by!(series_id, vol_number)` — fetch a volume by composite key, raise if absent
- Replace all three direct `Repo` calls in `PdfImportLive` and `SeriesManagementLive` with the new Catalog functions
- Remove `alias RpdReader.Repo` from both LiveViews

**Non-Goals:**
- Changing any behaviour visible to users
- Touching other LiveViews or other Repo call-sites
- Adding caching or preloading logic

## Decisions

**Bang functions (`get_series!` / `get_volume_by!`)**
The call-sites use `Repo.get!` (raises on miss), so the Catalog equivalents should also raise. Using bang conventions means callers do not need to pattern-match on `{:ok, _} / nil`, keeping the replacement a true one-for-one substitution.

**`get_volume_by!(series_id, vol_number)` signature over a keyword list**
The single call-site passes exactly these two fields. A two-argument function is more explicit and easier to read at the call-site than `get_volume_by!(series_id: id, number: n)`. Internally it delegates to `Repo.get_by!`.

**No new `alias` in LiveViews**
Both LiveViews already `alias RpdReader.Catalog`, so no new alias is needed. Only the `alias RpdReader.Repo` line is removed.

## Risks / Trade-offs

[Minimal blast radius] Both new functions are thin wrappers around existing `Repo` calls already in production use — no new query logic is introduced.

[Test coverage] `Catalog` already has comprehensive tests; the two new functions follow the same pattern as existing `get_*` functions and are easily covered with one or two test cases each.

## Migration Plan

1. Add `get_series!/1` and `get_volume_by!/2` to `catalog.ex` with unit tests
2. Replace Repo calls in `PdfImportLive` and `SeriesManagementLive`
3. Remove `alias RpdReader.Repo` from both LiveViews
4. Run `mix precommit` — no migrations needed

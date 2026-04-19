## Why

The operations stub on the series admin detail page needs to become a real, usable panel. Admins currently have no UI to configure targeted scrape/parse operations — they can only trigger a full re-scrape via the old scrapper page or use individual one-off buttons. The new panel exposes the full power of `OperationDispatcher` in a clear, guided form.

## What Changes

- Replace operations stub in `SeriesAdminShowLive` with full configurable panel
- Artifact selector: Chapter list / Series meta / Cover / Chapters
- Operation type: Fetch / Parse / Full (invalid combos disabled, not hidden)
- Scope: All / Missing (label adapts per operation) / Range (range input with live validation)
- Source URL selector: populated from `series.source_urls`; shown only for Fetch/Full
- Range input: live-validated via `ChapterRange.parse/2` with `max: series.last_chapter`; inline feedback (chapter count or error); Run button disabled when invalid
- On submit: dispatches `OperationDispatcher` job; adds to series-scoped log viewer selector
- Visual design via `/frontend-design:frontend-design`

## Capabilities

### New Capabilities

- `series-operations-panel`: Configurable operations form on the series admin detail page

### Modified Capabilities

- `admin-series-detail`: Operations stub replaced with real panel

## Impact

- `lib/rpd_reader_web/live/series_admin_show_live.ex` — new form component and event handler
- Depends on `series-operation-dispatcher` (provides `OperationDispatcher`)
- Depends on `chapter-range-notation` (provides `ChapterRange`)
- Depends on `admin-series-detail` (provides the host page)

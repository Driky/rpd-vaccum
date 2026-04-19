## Why

The current scrapper page mixes a "new scrape" form, an inline job log viewer, and a per-series accordion of controls — all accessible to non-admins. `SeriesManagementLive` is a second, separate page for the same series data. As health signals and operations multiply, the accordion model doesn't scale. Admins need a clean series list that acts as a navigation hub to per-series management.

## What Changes

- New `SeriesAdminLive` at `/admin/series` — series cards with health indicators; each card is a navigation link to `/admin/series/:slug`; admin-only
- `[+ New series]` button opens a modal: admin pastes a URL → dispatches `ScrapeSeriesPage` job
- Multi-job log viewer at top of page: visible when any scrape jobs are active; `<select>` dropdown to choose which job's log to display; PubSub-driven streaming
- Old `/scrapper` page and its accordion controls are retired; `ScrapperLive` removed
- Visual design via `/frontend-design:frontend-design`

## Capabilities

### New Capabilities

- `admin-series-list`: Series list page with health indicators, new-series modal, and multi-job log viewer

### Modified Capabilities

- `job-based-scrapping`: Multi-job PubSub subscription pattern (track multiple active jobs, select which log to view)

## Impact

- New `lib/rpd_reader_web/live/series_admin_live.ex` (replaces shell from admin-routing-and-access)
- `lib/rpd_reader_web/router.ex` — remove ScrapperLive route
- Delete `lib/rpd_reader_web/live/scrapper_live.ex`
- `series_info` health data from `fix-reparse-button` and `missing-chapters-display` changes used here

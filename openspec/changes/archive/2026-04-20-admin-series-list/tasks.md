## 1. SeriesAdminLive Module

- [x] 1.1 Implement `mount/3` loading all series via `Catalog.list_series/0`
- [x] 1.2 Subscribe to PubSub `"scrape:series_list"` for live series-info updates
- [x] 1.3 Handle PubSub broadcast to refresh series list in assigns
- [x] 1.4 Wire multi-job log viewer assigns: `active_jobs: []`, `selected_job_id: nil`
- [x] 1.5 Subscribe to Oban PubSub events for job state changes

## 2. Series Card Component

- [x] 2.1 Use `/frontend-design:frontend-design` to design the admin series card layout
- [x] 2.2 Implement series card with title, chapter count, missing-raw badge (yellow), missing-chapters badge (red)
- [x] 2.3 Add link from card to `/admin/series/:slug`
- [x] 2.4 Add quick-action trigger on card (fetch chapter list button)

## 3. New Series Modal

- [x] 3.1 Add `[+ New Series]` button to page header
- [x] 3.2 Implement modal with URL input and series name field
- [x] 3.3 Handle `"create_series"` event: validate input, create series record, redirect to detail page
- [x] 3.4 Show validation errors inline in modal

## 4. Multi-Job Log Viewer

- [x] 4.1 Use `/frontend-design:frontend-design` to design the log viewer panel with `<select>` dropdown
- [x] 4.2 Implement job selector `<select>` listing `active_jobs` by label
- [x] 4.3 Render log lines for `selected_job_id` from job state assigns
- [x] 4.4 Handle `"select_job"` event to switch displayed log
- [x] 4.5 Append new log entries via PubSub broadcasts for each active job

## 5. Tests

- [x] 5.1 Test page renders series list with badges
- [x] 5.2 Test new series modal creates series and redirects
- [x] 5.3 Test modal shows validation error for invalid URL
- [x] 5.4 Test non-admin user cannot access `/admin/series`

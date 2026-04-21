## 1. SeriesAdminShowLive Module

- [x] 1.1 Implement `mount/3`: load series by slug, build `series_info`, redirect 404 if not found
- [x] 1.2 Add `find_jobs_for_series/1` query in `JobQueries` (oban_jobs WHERE args->>'series_id' = id)
- [x] 1.3 Wire series-scoped multi-job log viewer assigns: `active_jobs`, `selected_job_id`
- [x] 1.4 Subscribe to Oban PubSub for jobs associated with this series
- [x] 1.5 Handle job state broadcasts to update `active_jobs` and log entries

## 2. Series Health Section

- [x] 2.1 Use `/frontend-design:frontend-design` to design health status panel
- [x] 2.2 Render chapter count, missing-raw count, missing-chapters count with colored badges
- [x] 2.3 Add "Re-fetch chapter list" quick action button wired to FetchChapterList job

## 3. Metadata Section

- [x] 3.1 Migrate series metadata display from `SeriesManagementLive` to `SeriesAdminShowLive`
- [x] 3.2 Migrate series metadata edit form (title, cover URL, source URLs)
- [x] 3.3 Migrate save/update event handlers for metadata

## 4. Volumes Section

- [x] 4.1 Migrate volumes list display from `SeriesManagementLive`
- [x] 4.2 Migrate add/edit/delete volume handlers

## 5. Danger Zone

- [x] 5.1 Add "Delete Series" button with inline confirmation (requires typing series name)
- [x] 5.2 Implement `handle_event("delete_series", ...)` with cascade deletion
- [x] 5.3 Add PDF import trigger (if applicable — link to existing flow)

## 6. Series-Scoped Log Viewer

- [x] 6.1 Use `/frontend-design:frontend-design` to design the series-detail log viewer panel
- [x] 6.2 Implement job `<select>` dropdown with series-scoped active jobs
- [x] 6.3 Render log lines for selected job
- [x] 6.4 Add "No active jobs" empty state

## 7. Operations Panel Stub

- [x] 7.1 Add placeholder section "Operations" with "coming soon" text (wired in `series-operations-panel` change)

## 8. Remove SeriesManagementLive

- [x] 8.1 Delete `series_management_live.ex` after migration is complete
- [x] 8.2 Remove `series_management_live.html.heex` template if separate
- [x] 8.3 Remove route from router (handled in `admin-routing-and-access` but verify clean removal)

## 9. Tests

- [x] 9.1 Test page loads series by slug with correct assigns
- [x] 9.2 Test 404 redirect for unknown slug
- [x] 9.3 Test metadata update saves correctly
- [x] 9.4 Test delete series removes series and redirects to list
- [x] 9.5 Test non-admin cannot access page

## 1. SeriesAdminShowLive Module

- [ ] 1.1 Implement `mount/3`: load series by slug, build `series_info`, redirect 404 if not found
- [ ] 1.2 Add `find_jobs_for_series/1` query in `JobQueries` (oban_jobs WHERE args->>'series_id' = id)
- [ ] 1.3 Wire series-scoped multi-job log viewer assigns: `active_jobs`, `selected_job_id`
- [ ] 1.4 Subscribe to Oban PubSub for jobs associated with this series
- [ ] 1.5 Handle job state broadcasts to update `active_jobs` and log entries

## 2. Series Health Section

- [ ] 2.1 Use `/frontend-design:frontend-design` to design health status panel
- [ ] 2.2 Render chapter count, missing-raw count, missing-chapters count with colored badges
- [ ] 2.3 Add "Re-fetch chapter list" quick action button wired to FetchChapterList job

## 3. Metadata Section

- [ ] 3.1 Migrate series metadata display from `SeriesManagementLive` to `SeriesAdminShowLive`
- [ ] 3.2 Migrate series metadata edit form (title, cover URL, source URLs)
- [ ] 3.3 Migrate save/update event handlers for metadata

## 4. Volumes Section

- [ ] 4.1 Migrate volumes list display from `SeriesManagementLive`
- [ ] 4.2 Migrate add/edit/delete volume handlers

## 5. Danger Zone

- [ ] 5.1 Add "Delete Series" button with inline confirmation (requires typing series name)
- [ ] 5.2 Implement `handle_event("delete_series", ...)` with cascade deletion
- [ ] 5.3 Add PDF import trigger (if applicable — link to existing flow)

## 6. Series-Scoped Log Viewer

- [ ] 6.1 Use `/frontend-design:frontend-design` to design the series-detail log viewer panel
- [ ] 6.2 Implement job `<select>` dropdown with series-scoped active jobs
- [ ] 6.3 Render log lines for selected job
- [ ] 6.4 Add "No active jobs" empty state

## 7. Operations Panel Stub

- [ ] 7.1 Add placeholder section "Operations" with "coming soon" text (wired in `series-operations-panel` change)

## 8. Remove SeriesManagementLive

- [ ] 8.1 Delete `series_management_live.ex` after migration is complete
- [ ] 8.2 Remove `series_management_live.html.heex` template if separate
- [ ] 8.3 Remove route from router (handled in `admin-routing-and-access` but verify clean removal)

## 9. Tests

- [ ] 9.1 Test page loads series by slug with correct assigns
- [ ] 9.2 Test 404 redirect for unknown slug
- [ ] 9.3 Test metadata update saves correctly
- [ ] 9.4 Test delete series removes series and redirects to list
- [ ] 9.5 Test non-admin cannot access page

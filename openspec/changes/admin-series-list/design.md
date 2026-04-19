## Context

`ScrapperLive` has a "start new scrape" form, an inline log viewer (driven by `?job_id=` query param), and a per-series accordion with inline controls. `SeriesManagementLive` has a separate series list for CRUD. Both are going away in favor of a clean list page where each card navigates to the series detail page.

## Goals / Non-Goals

**Goals:**
- Clean series list as the admin entry point; health at a glance; navigate to detail for all operations
- New series scrape via `[+ New]` modal
- Multi-job log viewer that doesn't require a URL param

**Non-Goals:**
- Per-series operations (those belong on the detail page)
- Pagination (series count is small)

## Decisions

### 1. Cards as links, not accordions

Removes expanded/collapsed state management, simplifies the template, and scales to any number of health signals without cramming them into a small accordion.

### 2. Multi-job log viewer with `<select>` selector

The page tracks `active_jobs: [%{id, label}]` in assigns. When a job starts (either from `[+ New]` or an existing subscription), it's prepended to the list. A `<select>` bound to `selected_job_id` controls which log is shown. PubSub subscriptions are managed per job ID. On job completion, the job is removed from `active_jobs` (or kept briefly for review — TBD during implementation).

The old `?job_id=` pattern is dropped: the selector is simpler and supports multiple concurrent jobs naturally.

### 3. New series modal

Opens on `[+ New]` click. Single URL input field. On submit: extract slug, dispatch `ScrapeSeriesPage`, subscribe to PubSub, add job to `active_jobs`, close modal. Invalid/blank URL shows inline error.

### 4. Health badge design

Four possible badges per card (all optional): chapter count (always shown), red "N gaps", yellow "N no raw", orange "N need reparse". Visual design delegated to `/frontend-design` skill.

## Risks / Trade-offs

- [Multiple simultaneous scrapes] PubSub subscription list must be cleaned up on job completion to avoid memory leaks. → Handle in `handle_info({:job_state, _, terminal_state})` by unsubscribing and removing from `active_jobs`.

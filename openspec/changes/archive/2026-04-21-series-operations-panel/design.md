## Context

`SeriesAdminShowLive` has an operations stub placeholder. This change replaces it with a form that expresses 3 dimensions (artifact × operation × scope) plus optional range input and source URL, then dispatches an `OperationDispatcher` job.

## Goals / Non-Goals

**Goals:**
- Intuitive form guiding valid artifact/operation/scope combinations
- Live range validation with helpful feedback
- Job dispatch wired to series-scoped log viewer

**Non-Goals:**
- Batch operations across multiple series
- Real-time per-chapter progress within the log viewer (that's the existing log stream)

## Decisions

### 1. Radio buttons for all three dimensions

Mutually exclusive choices with a small option set; radio is the right affordance. Avoids hiding options in dropdowns, keeping the full decision space visible.

### 2. Disable invalid combinations, don't hide them

Cover + Parse is disabled (not hidden). Parse options disabled when no raw data exists for the artifact. This preserves orientation — the user can see what's possible even if some options aren't available right now.

### 3. "Missing" label adapts per operation type

- Fetch + Chapters + Missing → "chapters without raw data"
- Parse + Chapters + Missing → "chapters not in catalog"
- Full + Chapters + Missing → "chapters not in catalog"

The label is set dynamically in the template based on the current `operation` assign.

### 4. Range input validates on blur, shows live feedback

On blur: call `ChapterRange.parse/2` with `max: series.last_chapter`. Display either "N chapters" (success) or the error message. Run button disabled when `range_error` assign is non-nil. Uses `phx-blur` binding.

### 5. On submit: optimistic UX

Immediately add the dispatched job to the `active_jobs` list and set the log viewer to show it. The `OperationDispatcher` runs asynchronously; PubSub events drive the log viewer update.

## Risks / Trade-offs

- [Combination explosion] 4 artifacts × 3 operations × 3 scopes = 36 combinations; only ~20 are valid. Disabling invalid options avoids illegal state without hiding the model from the user.
- [Range cap freshness] `series.last_chapter` comes from `series_info`, which is loaded on page mount. If a chapter list fetch just completed (updating the known max), the cap won't update until the page remounts. → Acceptable; the user can reload the page after a chapter list fetch to update the cap.

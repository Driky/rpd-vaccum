## Context

The operations panel on `SeriesAdminShowLive` dispatches scrape/parse jobs. It currently hides the source URL `<select>` when a series has no saved `source_urls`. This silently passes `nil` as `source_url` to `OperationDispatcher`, which unconditionally calls `AdapterRegistry.for_url(nil)` → `URI.parse(nil)` → crash.

Two independent fixes are needed: a UI fix that always gives the operator a way to supply a URL, and a defensive worker fix that doesn't crash when `source_url` is absent.

## Goals / Non-Goals

**Goals:**
- Always render a usable source URL input for `fetch`/`full` operations.
- Prevent Run when no effective URL is available.
- Harden `OperationDispatcher` against `nil` source URLs regardless of UI state.

**Non-Goals:**
- Persisting a newly entered URL back to `source_urls`.
- Managing source URLs (add/remove/edit saved URLs).

## Decisions

### Toggle vs. always-editable text field
Two options: (A) always show an editable text field pre-filled with the saved URL, (B) toggle between a saved-URL dropdown and a new-URL text input.

**Decision: toggle (Option B).**  
Rationale: preserves the dropdown UX for operators who switch between multiple saved URLs regularly. A text field alone loses that discoverability and risks typos overwriting a known-good URL.

### State model: `op_url_mode`
A new assign `op_url_mode :: "saved" | "new"` drives which control is visible:
- Defaults to `"saved"` when `source_urls != []`, `"new"` when empty (toggle hidden).
- Switching to `"saved"` resets `op_source_url` to the first saved URL.
- Switching to `"new"` resets `op_source_url` to `nil`.
- Both the `<select>` and the text `<input>` emit `source_url` via `op_change`, keeping a single assign as the effective URL.

### Run button disabled hint
When disabled due to missing URL, a `<p>` in red is rendered below the Run button (not inside it). This avoids mutating button text and keeps the label stable.

### Worker nil guard placement
The guard is applied in `perform/1`, before routing — the soonest point after args are parsed. Parse-only operations don't use `source_url` at all (they work from stored raw results), so `adapter_module` can remain `nil` for those paths without issue.

## Risks / Trade-offs

- [Risk] Operator enters a URL on "Enter new URL" but doesn't save it → it disappears after navigation.  
  → Accepted per scope. A future "save URL" action is out of scope here.

- [Risk] Toggle state (`op_url_mode`) is not reflected in the Oban job args → the mode itself doesn't need to be stored, only the resolved `source_url` matters downstream.
  → No action needed.

## Open Questions

_(none — all decisions made)_

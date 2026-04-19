## Context

Two LiveView files mix multiple distinct UI sections inside a single render path, making them hard to navigate:

- `JobsLive` (327 lines): `render/1` contains both the paginated job list (`:index` action) and the job detail view (`:show` action) in one block, with branching on `@live_action`.
- `ScrapperLive` (564 lines): `series_card/1` is a 145-line function component that combines card header (title, metadata, source badge) with deeply nested scrape controls (form, status banner, log viewer).

This is a pure render restructuring — no logic, no state, no routes change.

## Goals / Non-Goals

**Goals:**
- Named sub-components that describe a coherent piece of UI
- Shorter top-level render functions that read as an outline
- No behavior changes, no logic moves, no new modules

**Non-Goals:**
- Extracting these components into separate files
- Any logic or state changes
- Touching other LiveViews

## Decisions

**`JobsLive`: `job_list/1` + `job_detail/1` sub-components**
`render/1` currently pattern-matches on `@live_action`. Each branch becomes a named component. `render/1` becomes:

```heex
<%= if @live_action == :show do %>
  <.job_detail job={@job} ... />
<% else %>
  <.job_list jobs={@jobs} ... />
<% end %>
```

Named components make the two-mode structure immediately legible.

**`ScrapperLive`: `series_card_header/1` + `series_card_controls/1`**
`series_card/1` has a natural seam between the header section (series title, format badge, chapter count) and the controls section (scrape form, status, log viewer). Splitting at that seam halves the size of each component and names the intent.

`series_card/1` becomes a thin wrapper:

```heex
<.series_card_header series={@series} ... />
<.series_card_controls series={@series} scrape_status={@scrape_status} ... />
```

**All sub-components stay private (`defp`) in their respective LiveView files**
No new modules. Visibility is unchanged. The split is purely structural within each file.

## Risks / Trade-offs

[Attr threading] Each sub-component needs all the assigns it uses passed explicitly as attrs. This is mechanical but must be complete — any missing attr produces a compile-time warning or runtime error. → Mitigated by running `mix precommit` immediately after each split.

[No test changes needed] These are render-only components with no new logic. Existing integration tests cover rendered output end-to-end.

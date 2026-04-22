---
name: fix-title-synopsis-override
type: proposal
status: proposed
---

# Fix: title/synopsis override not rendered in reader

## Problem

The `Series` catalog record carries two sets of title/synopsis fields:

| Field | Source |
|---|---|
| `title`, `synopsis` | Scraped from the source site |
| `title_override`, `synopsis_override` | Set manually by the admin |

The override fields are saved correctly by the admin (via `Catalog.update_series_overrides/3`
and the `SeriesAdminShowLive` metadata form), but the reader never uses them.

`series_show_live.ex` (lines 256–257) assigns:

```elixir
|> assign(:series_title, (meta && meta.title) || series_slug)
|> assign(:synopsis,     meta && meta.synopsis)
```

These two lines ignore `title_override` and `synopsis_override`, so any override a user
saves is silently discarded when rendering the reader.

The same problem affects the series index page wherever `series.title` is rendered
from the result of `Catalog.list_series/0` — the override is not surfaced there either.

## Goal

- Every place the reader renders a series title or synopsis should prefer the override when
  it is non-empty, falling back to the scraped value.
- The admin page should display the original scraped title/synopsis as a small hint below the
  override input fields (so the admin knows what the original value was when editing).

## Scope

**Reader pages:**
- `series_show_live.ex` — series page header (title + synopsis)
- `series_index_live.ex` / series components — series cards on the home page

**Admin page:**
- `series_admin_show_live.ex` — add a "Scraped title: …" / "Scraped synopsis: …" hint below each override field, visible only when the field differs from the override

**Not in scope:**
- The scrapper page (`scrapper_live.ex`) always shows scraped data by design.
- The admin form pre-fill (already uses `title_override || title` correctly at line 1109–1110).

## Acceptance criteria

1. When a series has a non-empty `title_override`, the reader series page and home page cards
   show the override title instead of the scraped title.
2. When a series has a non-empty `synopsis_override`, the reader series page shows the override
   synopsis instead of the scraped synopsis.
3. When there is no override (field is nil or empty string), the scraped value is shown — no
   regression for series without overrides.
4. On the admin series detail page, below the "Title override" input, a muted hint line reads
   `Scraped title: <original>` — visible only when the override is non-empty (i.e. when it
   actually differs from what the form would show without an override).
5. Same hint for synopsis: `Scraped synopsis: <original>`.
6. All existing tests pass; new tests cover the override-vs-scraped precedence.

---
name: fix-continue-reading-up-to-date
type: proposal
status: proposed
---

# Fix: "Continue Reading" shows wrong chapter when all chapters are read

## Problem

### Volumed series (reported)

`Reading.next_to_read_volumed/2` finds the first unread chapter ordered by
`(volume.number ASC, chapter.volume_number ASC)`.  
When **all available chapters have been read** (i.e. no unread chapters exist), it falls
back to the first chapter in the series:

```elixir
# All chapters read or no unread — point to the first chapter
Repo.one(from c in Chapter, ..., order_by: [asc: v.number, asc: c.volume_number], limit: 1)
|| %{volume: nil, number: 1}
```

For Quest Academy (volumes starting at Vol 7, Ch 30), this means "Continue Reading"
silently points back to Volume 7 Chapter 30 instead of indicating the reader is up to date.

### Flat series (same root cause)

`next_to_read_flat/2` always returns `%{volume: nil, number: max_read_global + 1}` when
there is a max read chapter — regardless of whether that next chapter exists.  
If the last available chapter is read, the button points to a non-existent chapter.

## Goal

- `next_to_read/2` returns `nil` when the user has read **all** available chapters (or when
  there are no chapters at all).
- The `series_show_live` UI replaces the "Continue Reading" button with a
  **"You're all caught up ✓"** message whenever `next_to_read` returns `nil`.

## Behaviour matrix

| State | `next_to_read` returns | UI |
|---|---|---|
| Never read, chapters exist | first chapter | "Start Reading" / "Continue Reading" |
| Partially read | next unread chapter | "Continue Reading Ch N" |
| All chapters read | `nil` | "You're all caught up ✓" |
| No chapters in DB | `nil` | "You're all caught up ✓" (or no CTA) |

## Affected code

- `reader/lib/rpd_reader/reading.ex` — `next_to_read_volumed/2` and `next_to_read_flat/2`
- `reader/lib/rpd_reader_web/live/series_show_live.ex` — `continue_reading_cta` component
  and the assign that feeds it

## Acceptance criteria

1. For a volumed series where all chapters have been read, `next_to_read/2` returns `nil`.
2. For a flat series where all chapters have been read, `next_to_read/2` returns `nil`.
3. For a series with no chapters, `next_to_read/2` returns `nil`.
4. When `next_chapter` is `nil`, the series show page renders "You're all caught up ✓"
   instead of the "Continue Reading" link.
5. For a partially-read series the existing button behaviour is unchanged.
6. For an unread series (no read chapters) the existing button behaviour is unchanged.
7. All existing tests pass; new tests cover the nil-return paths.

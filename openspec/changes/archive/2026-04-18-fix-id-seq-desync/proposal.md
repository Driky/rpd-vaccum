## Why

`read_chapters` is a join table whose natural identity is the pair `(user_id, chapter_id)`.
Giving it a surrogate `id` primary key introduced a PostgreSQL sequence that drifted out of
sync after a `pg_restore`, causing every `Reading.mark_read/2` call to crash the LiveView
with an `Ecto.ConstraintError` (PK collision — not caught by `on_conflict: :nothing` because
its `conflict_target` only covers the secondary unique index, not the primary key).
Fixing the sequence is a band-aid; the root fix is to remove the surrogate key entirely.

## What Changes

- Drop the surrogate `id` column and `read_chapters_id_seq` sequence from `read_chapters`.
- Promote `(user_id, chapter_id)` to the composite primary key.
- Drop the now-redundant secondary unique index on `(user_id, chapter_id)`.
- Update `ReadChapter` schema to `@primary_key false` with composite PK fields.
- Simplify `mark_read/2`: remove `conflict_target` (the composite PK is the only constraint).

## Capabilities

### New Capabilities

- `read-chapter-composite-pk`: `read_chapters` table uses a composite primary key
  `(user_id, chapter_id)` with no surrogate `id`, making upsert logic immune to
  sequence desync.

### Modified Capabilities

<!-- none — no spec-level behaviour changes; the reading-progress contract is unchanged -->

## Impact

- `reader/priv/repo/migrations/` — one new migration (drop `id`, promote composite PK)
- `reader/lib/rpd_reader/reading/read_chapter.ex` — `@primary_key false`, composite PK
- `reader/lib/rpd_reader/reading.ex` — simplify `mark_read/2` (drop `conflict_target`)
- No API surface or LiveView behaviour changes
- The production hotfix (sequence reset) remains in place until this migration deploys

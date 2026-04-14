## Context

`read_chapters` tracks which chapters a user has read. It was created with a
surrogate `id` bigint primary key (Ecto default), plus a unique index on
`(user_id, chapter_id)`. After a `pg_restore`, the `read_chapters_id_seq`
sequence reverted to a lower value than the actual max row ID, causing PK
collisions on every insert. The `on_conflict: :nothing` in `mark_read/2`
targets `conflict_target: [:user_id, :chapter_id]` (the secondary unique index),
so PostgreSQL does not treat the PK collision as a "do nothing" case and instead
raises an error.

The surrogate `id` has no semantic value — nothing queries or joins on it.
The `(user_id, chapter_id)` pair is the natural, stable identity of the row.

## Goals / Non-Goals

**Goals:**
- Remove the surrogate `id` column and its sequence from `read_chapters`
- Make `(user_id, chapter_id)` the composite primary key
- Eliminate the sequence-desync class of failure for this table forever
- Simplify the upsert call in `mark_read/2`

**Non-Goals:**
- Fixing sequence desync for other tables (handled by existing migration for
  `chapters_id_seq`; `series_id_seq` is corrected by the production hotfix and
  does not share the same risk pattern)
- Changing reading-progress behaviour or API

## Decisions

### Composite primary key over sequence sync migration

**Decision**: Drop the surrogate `id` and use `(user_id, chapter_id)` as the
composite PK, rather than adding another `setval` migration.

**Rationale**: A sequence sync is a patch for the wrong abstraction. A join
table whose only identity is the FK pair should not have a surrogate PK. With
a composite PK, `on_conflict: :nothing` covers the one and only unique
constraint on the table — no `conflict_target` needed. No sequence → no
desync possible.

**Alternatives considered**:
- *Sequence sync migration* (like `sync_chapters_id_seq`): fast to write, but
  does not fix the structural issue. The next `pg_restore` would re-introduce
  the problem.
- *`on_conflict: :replace_all`*: overshoots — would update `read_at` on every
  re-mark, which is semantically wrong.
- *Catch `Ecto.ConstraintError` in the handler*: error-handling as a workaround
  for a preventable structural issue.

### `@primary_key false` in Ecto schema

**Decision**: Set `@primary_key false` on `ReadChapter` and declare `user_id`
and `chapter_id` as `belongs_to` fields with `primary_key: true`.

**Rationale**: Ecto supports composite PKs via `@primary_key false`; all other
operations (`Repo.insert`, `Repo.delete_all`, queries) remain unchanged because
`ReadChapter` is never fetched by PK — only queried/deleted by condition.

## Risks / Trade-offs

- **Migration is destructive (drops a column)** → Rollback drops the composite
  PK and re-adds `id` with `DEFAULT nextval(...)`. Old sequence must be
  re-created. Down migration provided but restoring data already inserted
  after upgrade is not possible (column was gone). Acceptable: this is a
  low-traffic internal table with no external consumers.

- **Existing data**: All current `(user_id, chapter_id)` pairs are already
  unique (enforced by the existing unique index), so the composite PK promotion
  has no data-loss risk.

## Migration Plan

1. Deploy the migration in a release (zero-downtime — table is never locked
   for reads during `ALTER TABLE … DROP COLUMN` on Postgres 12+, and the
   table is small).
2. Verify: `\d read_chapters` shows no `id` column, PK is `(user_id, chapter_id)`.
3. Rollback if needed: `mix ecto.rollback` re-creates the `id` column and
   sequence, but previously inserted rows will have `id = NULL` until backfilled
   manually.

## Open Questions

<!-- none -->

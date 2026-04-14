## 1. Migration

- [x] 1.1 Write migration: drop `id` column, drop `read_chapters_id_seq`, add composite PK `(user_id, chapter_id)`, drop the now-redundant unique index on `(user_id, chapter_id)`
- [x] 1.2 Write `down/0`: drop composite PK, re-create `id bigserial` column and re-create the unique index

## 2. Schema

- [x] 2.1 Set `@primary_key false` on `ReadChapter`; mark `user_id` and `chapter_id` `belongs_to` fields with `primary_key: true`

## 3. Context

- [x] 3.1 Simplify `mark_read/2`: remove `conflict_target` from `Repo.insert!` (composite PK is the only constraint; `on_conflict: :nothing` alone suffices)

## 4. Tests

- [x] 4.1 Add test: `mark_read/2` on a new pair inserts a row
- [x] 4.2 Add test: `mark_read/2` on an existing pair is idempotent (no error, no duplicate)
- [x] 4.3 Run `mix precommit` and fix any failures

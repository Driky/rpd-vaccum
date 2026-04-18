## Why

`users_tokens` and `user_passkeys` carry surrogate integer primary keys whose
PostgreSQL sequences drift out of sync after data migrations, causing `Ecto.ConstraintError`
on every auth write. This is the third recurrence of the same failure class
(previously: `chapters_id_seq`, `read_chapters_id_seq`). The structural fix — already
proven for `read_chapters` — is to remove the surrogate key entirely and use the natural,
collision-proof identity that already exists in each table.

## What Changes

- Drop the surrogate `id` column and sequence from `users_tokens`; promote
  `(token, context)` to composite primary key.
- Drop the surrogate `id` column and sequence from `user_passkeys`; promote
  `credential_id` to primary key.
- Simplify `update_user_and_delete_all_tokens/1`: replace `t.id in ^ids` with
  `t.user_id == ^user.id` (the id map is no longer available).
- Change `delete_passkey/2` to accept a binary `credential_id` instead of an
  integer id; return `:ok` for unknown credentials (no auth existence leakage).
- Remove stale `unique_constraint(:credential_id)` from `UserPasskey` changeset
  (index dropped; PK constraint takes over).
- Settings LiveView: encode `credential_id` as URL-safe base64 in the template;
  decode in the handler with non-bang `Base.url_decode64/2` for graceful error
  handling.
- Phase 1 production hotfix (outside this change): `setval` both sequences to
  unblock login immediately before this migration ships.

## Capabilities

### New Capabilities

- `users-tokens-composite-pk`: `users_tokens` table uses a composite primary key
  `(token, context)` with no surrogate `id`, making all token inserts immune to
  sequence desync.
- `user-passkeys-natural-pk`: `user_passkeys` table uses `credential_id` as its
  primary key with no surrogate `id`.

### Modified Capabilities

<!-- No spec-level behaviour changes — auth and passkey contracts are unchanged -->

## Impact

- `reader/priv/repo/migrations/` — two new migrations
- `reader/lib/rpd_reader/accounts/user_token.ex` — `@primary_key false`, composite PK
- `reader/lib/rpd_reader/auth/user_passkey.ex` — `@primary_key {:credential_id, ...}`, drop `unique_constraint`
- `reader/lib/rpd_reader/accounts.ex` — `update_user_and_delete_all_tokens/1`, `delete_passkey/2`
- `reader/lib/rpd_reader_web/live/settings_live.ex` — template + handler
- `reader/test/rpd_reader/accounts_test.exs` — new passkey delete tests

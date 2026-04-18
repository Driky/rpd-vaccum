## Context

`users_tokens` and `user_passkeys` were created with surrogate `bigserial` primary
keys (Ecto's default). Neither table's `id` is referenced by any other table or
used by application code for lookups — all queries target the natural keys
(`token`+`context` and `credential_id` respectively). After data migrations that
insert rows with explicit IDs (bypassing sequences), the sequences drift behind
the actual max row ID, causing `Ecto.ConstraintError` on the next auto-incremented
insert.

The identical fix was already applied to `read_chapters` (archived change
`fix-id-seq-desync`): drop the surrogate key, promote the natural key to PK.

A Phase 1 production hotfix (`setval` both sequences) runs immediately to
unblock login. This change is Phase 2 — the permanent structural fix.

## Goals / Non-Goals

**Goals:**
- Eliminate the sequence-desync failure class for `users_tokens` and `user_passkeys`
- Preserve all existing auth behaviour and API contracts
- Simplify code that works around the id (id-based delete → user_id-based delete)
- Ensure the passkey-delete LiveView flow is robust against tampered input

**Non-Goals:**
- Fixing sequence desync for other tables (`series`, `chapters`, etc. — handled
  by `sync_*_id_seq` migrations)
- Changing session expiry, passkey registration, or any auth business logic
- Database-level auth changes beyond PK promotion

## Decisions

### Composite PK `(token, context)` for `users_tokens`

**Decision**: Drop `id`; make `(token, context)` the composite primary key and
drop the now-redundant unique index on that pair.

**Rationale**: The `(token, context)` pair is the natural, stable identity of
every token row. It is already the lookup key for every query in `UserToken`.
With it as the PK, inserts carry no sequence — sequence desync is impossible.

**Alternatives considered**:
- *`setval` migration* — patches the symptom, not the cause; re-breaks on next
  pg_restore.
- *UUID primary key* — introduces a new synthetic key with no benefit; still
  carries a sequence risk if populated from explicit IDs during migration.
- *`on_conflict: :nothing` on insert* — doesn't help for PK collisions (the
  conflict_target would be the token+context unique index, not the PK id).

### Natural PK `credential_id` for `user_passkeys`

**Decision**: Drop `id`; make `credential_id` (binary, 32–1023 bytes) the PK
and drop its unique index.

**Rationale**: WebAuthn credential IDs are guaranteed unique by the authenticator.
`credential_id` is already the lookup key in `authenticate_passkey/5`. No other
table references `user_passkeys.id`.

**Alternatives considered**:
- *Composite PK `(user_id, credential_id)`* — credential_id is globally unique
  by spec; adding user_id to the PK is redundant.

### `delete_passkey/2` accepts binary `credential_id`

**Decision**: Change the function signature from `(user, integer_id)` to
`(user, binary_credential_id)`.

**Rationale**: The integer id was only needed because it was the PK. After the
migration, credential_id is the identity. This also removes the awkward
encode/decode round-trip that an integer id in a phx-value would have required
anyway.

**LiveView encoding**: `credential_id` is an arbitrary binary. It must be
URL-safe base64 encoded in the template (`Base.url_encode64/2`) and decoded in
the handler (`Base.url_decode64/2` — non-bang, to handle tampered input
gracefully with a flash error rather than a process crash).

### `:ok` for unknown credential in `delete_passkey/2`

**Decision**: Return `:ok` when the credential is not found or doesn't belong
to the user, without raising or returning `{:error, :not_found}`.

**Rationale**: Exposing the existence of an auth object via API response is an
unnecessary information leak. The caller (LiveView) refreshes the passkey list
regardless of the result.

### Remove `unique_constraint(:credential_id)` from changeset

**Decision**: Drop the `unique_constraint` call; no replacement added.

**Rationale**: The constraint referenced the `user_passkeys_credential_id_index`
unique index, which is dropped by the migration. If a duplicate `credential_id`
is attempted (WebAuthn prevents this in practice), the PK constraint will raise
`Ecto.ConstraintError` — acceptable since this case should never occur in
production.

### `update_user_and_delete_all_tokens/1` simplified

**Decision**: Replace `Repo.delete_all(where t.id in ^ids)` with
`Repo.delete_all(where t.user_id == ^user.id)`.

**Rationale**: The existing code fetches all token structs, extracts their ids,
then deletes by those ids — a roundabout pattern necessitated by the surrogate
key. With composite PK, `t.id` no longer exists. Deleting directly by `user_id`
is equivalent, simpler, and safe (the tokens were already scoped to that user).

## Risks / Trade-offs

- **Migration drops columns** → Rollback re-adds `id bigserial PRIMARY KEY`,
  which assigns fresh sequential values to existing rows. Previously-inserted
  rows (after the up migration) will get new IDs. Acceptable: `id` had no
  semantic value and no external consumers.
- **Existing data**: All `(token, context)` pairs are already unique (enforced
  by the existing unique index); all `credential_id` values are already unique.
  PK promotion has no data-loss risk.
- **`Base.url_decode64!` → non-bang**: Non-bang returns `{:ok, bin} | :error`.
  The `:error` branch shows a flash message and leaves the passkey list
  unchanged. No security risk — user_id guard prevents cross-user deletes.

## Migration Plan

1. Apply Phase 1 hotfix on production (`setval` both sequences) to stop
   active errors — deploy this before the migration.
2. Deploy the two migrations in a release. Both are non-blocking
   (`ALTER TABLE DROP COLUMN` and `ADD PRIMARY KEY` acquire brief AccessExclusive
   locks but the tables are small and rarely contested).
3. Verify: `\d users_tokens` shows no `id` column, PK is `(token, context)`;
   `\d user_passkeys` shows no `id` column, PK is `credential_id`.
4. Rollback if needed: `mix ecto.rollback` re-adds `id` columns with fresh
   sequences — rows inserted post-migration get new auto-assigned IDs.

## Open Questions

<!-- none -->

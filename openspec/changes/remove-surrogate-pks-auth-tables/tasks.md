## 1. Production Hotfix (Phase 1)

- [ ] 1.1 Run `setval` on production to reset `users_tokens_id_seq` and `users_id_seq` — unblocks passkey login immediately

## 2. Migration: users_tokens composite PK

- [x] 2.1 Write migration `<ts>_remove_id_from_users_tokens.exs`: drop PK constraint, drop `id` column, drop unique index `users_tokens_context_token_index`, add composite PK `(token, context)`; write `down/0` to reverse
- [x] 2.2 Write tests: session token insert succeeds; duplicate `(token, context)` raises `Ecto.ConstraintError`; run `mix precommit` — red
- [x] 2.3 Update `UserToken` schema: `@primary_key false`, add `primary_key: true` to `token` and `context` fields
- [x] 2.4 Simplify `update_user_and_delete_all_tokens/1` in `accounts.ex`: replace `t.id in ^ids` with `t.user_id == ^user.id`
- [x] 2.5 Run `mix precommit` — green; commit

## 3. Migration: user_passkeys natural PK

- [x] 3.1 Write migration `<ts>_remove_id_from_user_passkeys.exs`: drop PK constraint, drop `id` column, drop unique index `user_passkeys_credential_id_index`, add PK `credential_id`; write `down/0` to reverse
- [x] 3.2 Write tests: `delete_passkey/2` with valid binary `credential_id` deletes and returns `:ok`; unknown credential returns `:ok`; wrong user returns `:ok` without deleting; run `mix precommit` — red
- [x] 3.3 Update `UserPasskey` schema: `@primary_key {:credential_id, :binary, autogenerate: false}`; remove `unique_constraint(:credential_id)` from changeset
- [x] 3.4 Change `delete_passkey/2` in `accounts.ex` to accept binary `credential_id`; look up by `credential_id: credential_id, user_id: user.id`; return `:ok` in both found and nil branches
- [x] 3.5 Update settings LiveView template: `phx-value-id={Base.url_encode64(pk.credential_id, padding: false)}`
- [x] 3.6 Update settings LiveView handler: `case Base.url_decode64(id, padding: false)` — on `:ok` call `delete_passkey`; on `:error` put_flash error
- [x] 3.7 Run `mix precommit` — green; commit

## 4. Full regression check

- [x] 4.1 Run full test suite (`mix precommit`) and fix any regressions
- [x] 4.2 Run `mix ecto.migrate` locally — verify both migrations apply cleanly
- [x] 4.3 Commit `tasks.md` with final checkbox state

# Spec: users_tokens Composite Primary Key

## Purpose

The `users_tokens` table uses a composite `(token, context)` primary key instead of a surrogate `id` column, eliminating any dependency on a PostgreSQL sequence.

## Requirements

### Requirement: users_tokens uses composite primary key
The `users_tokens` table SHALL have no surrogate `id` column. The composite
`(token, context)` SHALL be the primary key. No sequence SHALL exist for this table.

#### Scenario: Session token insert succeeds without sequence
- **WHEN** `Accounts.generate_user_session_token/1` is called
- **THEN** a row is inserted with the correct `token`, `context`, `user_id`, and
  `authenticated_at` values without any sequence-related error

#### Scenario: Duplicate token+context raises constraint error
- **WHEN** a `UserToken` with the same `token` and `context` is inserted twice
- **THEN** an `Ecto.ConstraintError` is raised on the second insert

#### Scenario: All tokens for a user are deleted on password update
- **WHEN** `Accounts.update_user_password/2` is called for a user who has active
  session tokens
- **THEN** all `users_tokens` rows for that user are deleted

#### Scenario: Schema has no id column
- **WHEN** the `users_tokens` table schema is inspected
- **THEN** no `id` column exists and the primary key is `(token, context)`

#### Scenario: Token inserts are immune to sequence desync
- **WHEN** no PostgreSQL sequence exists for `users_tokens`
- **THEN** `Accounts.generate_user_session_token/1` succeeds regardless of how
  the database was restored or populated

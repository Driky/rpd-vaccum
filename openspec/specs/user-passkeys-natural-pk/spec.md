# Spec: user_passkeys Natural Primary Key

## Purpose

The `user_passkeys` table uses `credential_id` (binary) as its natural primary key instead of a surrogate `id` column, eliminating any dependency on a PostgreSQL sequence.

## Requirements

### Requirement: user_passkeys uses credential_id as primary key
The `user_passkeys` table SHALL have no surrogate `id` column. `credential_id`
(binary) SHALL be the primary key. No sequence SHALL exist for this table.

#### Scenario: Passkey delete succeeds with valid credential_id
- **WHEN** `Accounts.delete_passkey/2` is called with a binary `credential_id`
  that belongs to the given user
- **THEN** the passkey row is deleted and `:ok` is returned

#### Scenario: Passkey delete on unknown credential returns :ok silently
- **WHEN** `Accounts.delete_passkey/2` is called with a `credential_id` that
  does not exist in the database
- **THEN** `:ok` is returned without raising or returning an error tuple

#### Scenario: Passkey delete is scoped to the requesting user
- **WHEN** `Accounts.delete_passkey/2` is called with a `credential_id` that
  belongs to a different user
- **THEN** `:ok` is returned and no row is deleted

#### Scenario: Settings LiveView renders passkey delete with encoded credential_id
- **WHEN** the settings page lists passkeys
- **THEN** each passkey delete button carries the `credential_id` encoded as
  URL-safe base64 in its `phx-value-id` attribute

#### Scenario: Settings LiveView handles invalid base64 in delete event gracefully
- **WHEN** a `delete_passkey` LiveView event arrives with a non-base64 `id` value
- **THEN** no exception is raised and a flash error is shown instead

#### Scenario: Schema has no id column
- **WHEN** the `user_passkeys` table schema is inspected
- **THEN** no `id` column exists and the primary key is `credential_id`

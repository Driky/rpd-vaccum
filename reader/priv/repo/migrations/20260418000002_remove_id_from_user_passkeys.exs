defmodule RpdReader.Repo.Migrations.RemoveIdFromUserPasskeys do
  @moduledoc """
  Removes the surrogate `id` column from `user_passkeys` and promotes
  `credential_id` (binary) to the primary key.

  The previous unique index on `credential_id` becomes redundant once
  it is the PK, so it is also dropped.

  Root fix for sequence-desync failures: no sequence → no desync possible.
  """
  use Ecto.Migration

  def up do
    execute "ALTER TABLE user_passkeys DROP CONSTRAINT user_passkeys_pkey"

    alter table(:user_passkeys) do
      remove :id
    end

    execute "DROP SEQUENCE IF EXISTS user_passkeys_id_seq"
    execute "ALTER TABLE user_passkeys ADD PRIMARY KEY (credential_id)"
    drop_if_exists unique_index(:user_passkeys, [:credential_id])
  end

  def down do
    execute "ALTER TABLE user_passkeys DROP CONSTRAINT user_passkeys_pkey"
    execute "CREATE SEQUENCE user_passkeys_id_seq"

    execute "ALTER TABLE user_passkeys ADD COLUMN id bigint NOT NULL DEFAULT nextval('user_passkeys_id_seq')"

    execute "ALTER SEQUENCE user_passkeys_id_seq OWNED BY user_passkeys.id"
    execute "ALTER TABLE user_passkeys ADD PRIMARY KEY (id)"
    create unique_index(:user_passkeys, [:credential_id])
  end
end

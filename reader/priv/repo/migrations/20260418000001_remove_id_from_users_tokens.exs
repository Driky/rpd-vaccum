defmodule RpdReader.Repo.Migrations.RemoveIdFromUsersTokens do
  @moduledoc """
  Removes the surrogate `id` column from `users_tokens` and promotes the
  natural `(token, context)` pair to the composite primary key.

  The previous unique index on `(context, token)` becomes redundant once
  those columns are the PK, so it is also dropped.

  Root fix for sequence-desync failures: no sequence → no desync possible.
  """
  use Ecto.Migration

  def up do
    execute "ALTER TABLE users_tokens DROP CONSTRAINT users_tokens_pkey"

    alter table(:users_tokens) do
      remove :id
    end

    execute "DROP SEQUENCE IF EXISTS users_tokens_id_seq"
    execute "ALTER TABLE users_tokens ADD PRIMARY KEY (token, context)"
    drop_if_exists unique_index(:users_tokens, [:context, :token])
  end

  def down do
    execute "ALTER TABLE users_tokens DROP CONSTRAINT users_tokens_pkey"
    execute "CREATE SEQUENCE users_tokens_id_seq"

    execute "ALTER TABLE users_tokens ADD COLUMN id bigint NOT NULL DEFAULT nextval('users_tokens_id_seq')"

    execute "ALTER SEQUENCE users_tokens_id_seq OWNED BY users_tokens.id"
    execute "ALTER TABLE users_tokens ADD PRIMARY KEY (id)"
    create unique_index(:users_tokens, [:context, :token])
  end
end

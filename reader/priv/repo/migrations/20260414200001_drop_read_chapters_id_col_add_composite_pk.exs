defmodule RpdReader.Repo.Migrations.DropReadChaptersIdColAddCompositePk do
  @moduledoc """
  Removes the surrogate `id` column from `read_chapters` and promotes the
  natural `(user_id, chapter_id)` pair to the composite primary key.

  The previous unique index on `(user_id, chapter_id)` becomes redundant once
  those columns are the PK, so it is also dropped.

  Root fix for sequence-desync failures: no sequence → no desync possible.
  """
  use Ecto.Migration

  def up do
    # Drop existing PK constraint (covers the `id` column)
    execute "ALTER TABLE read_chapters DROP CONSTRAINT read_chapters_pkey"
    # Drop the `id` column (removes its DEFAULT nextval expression too)
    alter table(:read_chapters) do
      remove :id
    end

    # Drop the now-orphaned sequence
    execute "DROP SEQUENCE IF EXISTS read_chapters_id_seq"
    # Promote (user_id, chapter_id) to composite primary key
    execute "ALTER TABLE read_chapters ADD PRIMARY KEY (user_id, chapter_id)"
    # Drop the now-redundant unique index on (user_id, chapter_id)
    drop_if_exists unique_index(:read_chapters, [:user_id, :chapter_id])
  end

  def down do
    # Remove composite PK
    execute "ALTER TABLE read_chapters DROP CONSTRAINT read_chapters_pkey"
    # Re-create the surrogate id sequence
    execute "CREATE SEQUENCE read_chapters_id_seq"
    # Re-add the `id` column; existing rows receive a nextval each
    execute "ALTER TABLE read_chapters ADD COLUMN id bigint NOT NULL DEFAULT nextval('read_chapters_id_seq')"
    # Bind the sequence to the column so it is dropped with it
    execute "ALTER SEQUENCE read_chapters_id_seq OWNED BY read_chapters.id"
    # Restore the original primary key
    execute "ALTER TABLE read_chapters ADD PRIMARY KEY (id)"
    # Re-create the unique index
    create unique_index(:read_chapters, [:user_id, :chapter_id])
  end
end

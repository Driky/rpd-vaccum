defmodule RpdReader.Repo.Migrations.MakeChaptersGlobalNumberNullableAndUpdateIndexes do
  use Ecto.Migration

  def up do
    # Drop the existing NOT NULL constraint and unique index on global_number
    drop_if_exists unique_index(:chapters, [:series_id, :global_number])

    alter table(:chapters) do
      modify :global_number, :integer, null: true
    end

    # Restore a regular unique index (allows multiple NULLs — Postgres treats
    # NULL as distinct from NULL in unique indexes, so volumed chapters with
    # global_number = NULL in the same series are naturally allowed)
    create unique_index(:chapters, [:series_id, :global_number])

    # Add unique index for volumed chapters
    create unique_index(:chapters, [:series_id, :volume_id, :volume_number])
  end

  def down do
    drop_if_exists unique_index(:chapters, [:series_id, :volume_id, :volume_number])
    drop_if_exists unique_index(:chapters, [:series_id, :global_number])

    alter table(:chapters) do
      modify :global_number, :integer, null: false
    end

    create unique_index(:chapters, [:series_id, :global_number])
  end
end

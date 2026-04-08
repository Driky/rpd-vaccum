defmodule RpdReader.Repo.Migrations.MakeChaptersGlobalNumberNullableAndUpdateIndexes do
  use Ecto.Migration

  # SQLite does not support ALTER TABLE MODIFY COLUMN.
  # We recreate the chapters table with global_number nullable.
  #
  # Note: we keep a REGULAR unique index on (series_id, global_number) rather
  # than a partial (WHERE volume_id IS NULL) one.  SQLite treats NULL as not
  # equal to NULL, so multiple volumed chapters with global_number = NULL in
  # the same series are naturally allowed without a partial index — and Ecto's
  # on_conflict/conflict_target requires a non-partial unique index.

  def up do
    execute "PRAGMA foreign_keys = OFF"

    execute """
    CREATE TABLE chapters_new (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      series_id INTEGER NOT NULL REFERENCES series(id) ON DELETE CASCADE,
      volume_id INTEGER REFERENCES volumes(id) ON DELETE SET NULL,
      global_number INTEGER,
      volume_number INTEGER,
      title TEXT NOT NULL,
      content TEXT NOT NULL,
      content_html TEXT NOT NULL,
      word_count INTEGER NOT NULL DEFAULT 0,
      source TEXT NOT NULL DEFAULT 'scraped',
      inserted_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )
    """

    execute "INSERT INTO chapters_new SELECT * FROM chapters"
    execute "DROP TABLE chapters"
    execute "ALTER TABLE chapters_new RENAME TO chapters"

    execute "PRAGMA foreign_keys = ON"

    # Restore the regular unique index (now allows NULL global_number per series)
    create unique_index(:chapters, [:series_id, :global_number])

    # Add unique index for volumed chapters: unique (series, volume, chapter-within-volume)
    create unique_index(:chapters, [:series_id, :volume_id, :volume_number])
  end

  def down do
    drop_if_exists unique_index(:chapters, [:series_id, :volume_id, :volume_number])
    drop_if_exists unique_index(:chapters, [:series_id, :global_number])

    execute "PRAGMA foreign_keys = OFF"

    execute """
    CREATE TABLE chapters_old (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      series_id INTEGER NOT NULL REFERENCES series(id) ON DELETE CASCADE,
      volume_id INTEGER REFERENCES volumes(id) ON DELETE SET NULL,
      global_number INTEGER NOT NULL,
      volume_number INTEGER,
      title TEXT NOT NULL,
      content TEXT NOT NULL,
      content_html TEXT NOT NULL,
      word_count INTEGER NOT NULL DEFAULT 0,
      source TEXT NOT NULL DEFAULT 'scraped',
      inserted_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )
    """

    execute "INSERT INTO chapters_old SELECT * FROM chapters WHERE global_number IS NOT NULL"
    execute "DROP TABLE chapters"
    execute "ALTER TABLE chapters_old RENAME TO chapters"

    execute "PRAGMA foreign_keys = ON"

    create unique_index(:chapters, [:series_id, :global_number])
  end
end

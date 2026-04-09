defmodule RpdReader.Repo.Migrations.MigrateReadChaptersToChapterId do
  use Ecto.Migration

  def up do
    # Step 1: Add nullable chapter_id FK column
    alter table(:read_chapters) do
      add :chapter_id, references(:chapters, on_delete: :delete_all)
    end

    # Step 2: Backfill chapter_id via JOIN on (series_id, global_number)
    execute("""
    UPDATE read_chapters
    SET chapter_id = (
      SELECT chapters.id
      FROM chapters
      WHERE chapters.series_id = read_chapters.series_id
        AND chapters.global_number = read_chapters.global_number
      LIMIT 1
    )
    """)

    # Step 3: Delete orphaned rows (reads for chapters no longer in DB)
    execute("DELETE FROM read_chapters WHERE chapter_id IS NULL")

    # Step 4: Add unique index on (user_id, chapter_id)
    create unique_index(:read_chapters, [:user_id, :chapter_id])

    # Step 5: Drop old unique indexes (if they exist)
    drop_if_exists unique_index(:read_chapters, [:user_id, :series_id, :global_number])
    drop_if_exists unique_index(:read_chapters, [:user_id, :series_slug, :chapter_number])
    drop_if_exists index(:read_chapters, [:user_id, :series_slug])

    # Step 6: Drop old columns (defensive — some may not exist in all environments
    # depending on which earlier migrations ran and what their state was at the time)
    existing =
      repo().query!("PRAGMA table_info(read_chapters)").rows
      |> Enum.map(fn [_, name | _] -> name end)
      |> MapSet.new()

    for col <- ~w(global_number series_id series_slug chapter_number) do
      if MapSet.member?(existing, col) do
        execute("ALTER TABLE read_chapters DROP COLUMN #{col}")
      end
    end
  end

  def down do
    alter table(:read_chapters) do
      add :series_slug, :string
      add :chapter_number, :integer
      add :series_id, :integer
      add :global_number, :integer
    end

    # Backfill from chapters (best-effort, orphans remain null)
    execute("""
    UPDATE read_chapters
    SET series_id = chapters.series_id,
        global_number = chapters.global_number
    FROM chapters
    WHERE chapters.id = read_chapters.chapter_id
    """)

    create unique_index(:read_chapters, [:user_id, :series_slug, :chapter_number])
    create index(:read_chapters, [:user_id, :series_slug])

    drop_if_exists unique_index(:read_chapters, [:user_id, :chapter_id])

    alter table(:read_chapters) do
      remove :chapter_id
    end
  end
end

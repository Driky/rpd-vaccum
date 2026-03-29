defmodule RpdReader.Repo.Migrations.CreateReadChapters do
  use Ecto.Migration

  def change do
    create table(:read_chapters) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :series_slug, :string, null: false
      add :chapter_number, :integer, null: false
      add :read_at, :utc_datetime, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:read_chapters, [:user_id, :series_slug, :chapter_number])
    create index(:read_chapters, [:user_id, :series_slug])
  end
end

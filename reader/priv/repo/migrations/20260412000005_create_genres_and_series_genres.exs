defmodule RpdReader.Repo.Migrations.CreateGenresAndSeriesGenres do
  use Ecto.Migration

  def change do
    create table(:genres) do
      add :name, :text, null: false
      add :slug, :text, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:genres, [:name])
    create unique_index(:genres, [:slug])

    create table(:series_genres, primary_key: false) do
      add :series_id, references(:series, on_delete: :delete_all), null: false
      add :genre_id, references(:genres, on_delete: :delete_all), null: false
    end

    execute "ALTER TABLE series_genres ADD PRIMARY KEY (series_id, genre_id)",
            "ALTER TABLE series_genres DROP CONSTRAINT series_genres_pkey"
  end
end

defmodule RpdReader.Repo.Migrations.AddSeriesSources do
  use Ecto.Migration

  def change do
    create table(:series_sources) do
      add :series_id, references(:series, on_delete: :delete_all), null: false
      add :url, :text, null: false
      add :last_used_at, :utc_datetime

      timestamps(updated_at: false, type: :utc_datetime)
    end

    create unique_index(:series_sources, [:series_id, :url])
  end
end

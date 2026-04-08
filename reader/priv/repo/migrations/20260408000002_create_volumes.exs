defmodule RpdReader.Repo.Migrations.CreateVolumes do
  use Ecto.Migration

  def change do
    create table(:volumes) do
      add :series_id, references(:series, on_delete: :delete_all), null: false
      add :number, :integer, null: false
      add :title, :string

      timestamps(type: :utc_datetime)
    end

    create unique_index(:volumes, [:series_id, :number])
  end
end

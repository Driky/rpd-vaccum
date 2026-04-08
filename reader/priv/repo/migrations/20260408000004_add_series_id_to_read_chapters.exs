defmodule RpdReader.Repo.Migrations.AddSeriesIdToReadChapters do
  use Ecto.Migration

  def change do
    alter table(:read_chapters) do
      add :series_id, :integer
      add :global_number, :integer
    end
  end
end

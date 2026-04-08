defmodule RpdReader.Repo.Migrations.CreateSeries do
  use Ecto.Migration

  def change do
    create table(:series) do
      add :slug, :string, null: false
      add :title, :string, null: false
      add :format, :string, null: false
      add :synopsis, :text
      add :source, :string, null: false, default: "scraped"
      add :pdf_processor, :string

      timestamps(type: :utc_datetime)
    end

    create unique_index(:series, [:slug])
  end
end

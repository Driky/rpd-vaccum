defmodule RpdReader.Repo.Migrations.CreateSeriesPipelineOverrides do
  use Ecto.Migration

  def change do
    create table(:series_pipeline_overrides) do
      add :adapter_module, :text, null: false
      add :series_id, references(:series, on_delete: :delete_all)
      add :fetch_backend, :text
      add :parse_module, :text
      add :opts, :map

      timestamps(type: :utc_datetime)
    end

    create unique_index(:series_pipeline_overrides, [:adapter_module, :series_id],
             name: :series_pipeline_overrides_adapter_series_unique
           )
  end
end

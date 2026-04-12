defmodule RpdReader.Repo.Migrations.CreateScrapeParsedResults do
  use Ecto.Migration

  def change do
    create table(:scrape_parsed_results) do
      add :oban_job_id, :bigint
      add :raw_result_id, references(:scrape_raw_results, on_delete: :delete_all), null: false
      add :parsed_data, :map, null: false
      add :parsed_at, :utc_datetime_usec, null: false
    end

    create index(:scrape_parsed_results, [:raw_result_id])
  end
end

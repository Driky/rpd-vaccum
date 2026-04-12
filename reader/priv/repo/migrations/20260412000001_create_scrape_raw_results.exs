defmodule RpdReader.Repo.Migrations.CreateScrapeRawResults do
  use Ecto.Migration

  def change do
    create table(:scrape_raw_results) do
      add :oban_job_id, :bigint
      add :artifact_type, :text, null: false
      add :series_id, references(:series, on_delete: :delete_all), null: false
      add :chapter_number, :integer
      add :adapter_module, :text, null: false
      add :url, :text, null: false
      add :raw_data, :text
      add :fetched_at, :utc_datetime_usec, null: false
    end

    # Unique partial index: only one raw result per (series, chapter_number) for chapter_content
    create unique_index(
             :scrape_raw_results,
             [:series_id, :chapter_number],
             where: "artifact_type = 'chapter_content'",
             name: :scrape_raw_results_series_chapter_unique
           )
  end
end

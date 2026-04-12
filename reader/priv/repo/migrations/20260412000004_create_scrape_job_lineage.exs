defmodule RpdReader.Repo.Migrations.CreateScrapeJobLineage do
  use Ecto.Migration

  def change do
    create table(:scrape_job_lineage, primary_key: false) do
      add :parent_job_id, :bigint, null: false
      add :child_job_id, :bigint, null: false
      add :inserted_at, :utc_datetime_usec, null: false
    end

    create constraint(:scrape_job_lineage, :pk, check: "parent_job_id IS NOT NULL AND child_job_id IS NOT NULL")
    execute "ALTER TABLE scrape_job_lineage ADD PRIMARY KEY (parent_job_id, child_job_id)",
            "ALTER TABLE scrape_job_lineage DROP CONSTRAINT scrape_job_lineage_pkey"
  end
end

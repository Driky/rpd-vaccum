defmodule RpdReader.Repo.Migrations.CreateScrapeJobLogs do
  use Ecto.Migration

  def change do
    create table(:scrape_job_logs) do
      add :oban_job_id, :bigint, null: false
      add :level, :text, null: false
      add :message, :text, null: false
      add :logged_at, :utc_datetime_usec, null: false
    end

    create index(:scrape_job_logs, [:oban_job_id])
  end
end

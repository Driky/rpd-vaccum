defmodule RpdReader.Repo.Migrations.AlterRawDataToBytea do
  use Ecto.Migration

  def change do
    execute(
      "ALTER TABLE scrape_raw_results ALTER COLUMN raw_data TYPE BYTEA USING raw_data::bytea",
      "ALTER TABLE scrape_raw_results ALTER COLUMN raw_data TYPE TEXT USING raw_data::text"
    )
  end
end

defmodule RpdReader.Repo.Migrations.AlterRawDataToBytea do
  use Ecto.Migration

  def change do
    execute(
      "ALTER TABLE scrape_raw_results ALTER COLUMN raw_data TYPE BYTEA USING convert_to(raw_data, 'UTF8')",
      "ALTER TABLE scrape_raw_results ALTER COLUMN raw_data TYPE TEXT USING convert_from(raw_data, 'UTF8')"
    )
  end
end

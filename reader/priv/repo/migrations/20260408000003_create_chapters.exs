defmodule RpdReader.Repo.Migrations.CreateChapters do
  use Ecto.Migration

  def change do
    create table(:chapters) do
      add :series_id, references(:series, on_delete: :delete_all), null: false
      add :volume_id, references(:volumes, on_delete: :nilify_all)
      add :global_number, :integer, null: false
      add :volume_number, :integer
      add :title, :string, null: false
      add :content, :text, null: false
      add :content_html, :text, null: false
      add :word_count, :integer, null: false, default: 0
      add :source, :string, null: false, default: "scraped"

      timestamps(type: :utc_datetime)
    end

    create unique_index(:chapters, [:series_id, :global_number])
  end
end

defmodule RpdReader.Repo.Migrations.SetQuestAcademyPdfProcessor do
  @moduledoc "Data migration: wire the quest-academy series to its dedicated PDF processor."

  use Ecto.Migration

  def up do
    execute("""
    UPDATE series
    SET pdf_processor = 'RpdReader.PdfProcessor.QuestAcademy'
    WHERE slug = 'quest-academy'
    """)
  end

  def down do
    execute("""
    UPDATE series
    SET pdf_processor = NULL
    WHERE slug = 'quest-academy'
    """)
  end
end

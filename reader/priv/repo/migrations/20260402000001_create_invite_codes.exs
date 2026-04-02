defmodule RpdReader.Repo.Migrations.CreateInviteCodes do
  use Ecto.Migration

  def change do
    create table(:invite_codes) do
      add :code, :string, null: false
      add :created_by_user_id, references(:users, on_delete: :nilify_all)
      add :used_by_user_id, references(:users, on_delete: :nilify_all)
      add :expires_at, :utc_datetime, null: false
      add :invalidated_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create unique_index(:invite_codes, [:code])
    create index(:invite_codes, [:created_by_user_id])
    create index(:invite_codes, [:used_by_user_id])
  end
end

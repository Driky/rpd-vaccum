defmodule RpdReader.Reading.ReadChapter do
  @moduledoc "Schema for tracking which chapters a user has read."

  use Ecto.Schema
  import Ecto.Changeset

  schema "read_chapters" do
    field(:read_at, :utc_datetime)

    belongs_to(:user, RpdReader.Accounts.User)
    belongs_to(:chapter, RpdReader.Catalog.Chapter)

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(read_chapter, attrs) do
    read_chapter
    |> cast(attrs, [:user_id, :chapter_id, :read_at])
    |> validate_required([:user_id, :chapter_id, :read_at])
    |> unique_constraint([:user_id, :chapter_id])
  end
end

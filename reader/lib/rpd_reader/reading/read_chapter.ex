defmodule RpdReader.Reading.ReadChapter do
  @moduledoc "Schema for tracking which chapters a user has read."

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key false
  schema "read_chapters" do
    belongs_to(:user, RpdReader.Accounts.User, primary_key: true)
    belongs_to(:chapter, RpdReader.Catalog.Chapter, primary_key: true)

    field(:read_at, :utc_datetime)

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(read_chapter, attrs) do
    read_chapter
    |> cast(attrs, [:user_id, :chapter_id, :read_at])
    |> validate_required([:user_id, :chapter_id, :read_at])
  end
end

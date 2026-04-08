defmodule RpdReader.Reading.ReadChapter do
  @moduledoc "Schema for tracking which chapters a user has read."

  use Ecto.Schema
  import Ecto.Changeset

  schema "read_chapters" do
    field(:series_slug, :string)
    field(:chapter_number, :integer)
    field(:series_id, :integer)
    field(:global_number, :integer)
    field(:read_at, :utc_datetime)

    belongs_to(:user, RpdReader.Accounts.User)

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(read_chapter, attrs) do
    read_chapter
    |> cast(attrs, [:user_id, :series_slug, :chapter_number, :read_at])
    |> validate_required([:user_id, :series_slug, :chapter_number, :read_at])
    |> unique_constraint([:user_id, :series_slug, :chapter_number])
  end
end

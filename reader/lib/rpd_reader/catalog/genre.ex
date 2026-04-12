defmodule RpdReader.Catalog.Genre do
  @moduledoc "Schema for a genre associated with series."

  use Ecto.Schema
  import Ecto.Changeset

  @type t() :: %__MODULE__{}

  schema "genres" do
    field(:name, :string)
    field(:slug, :string)

    many_to_many(:series, RpdReader.Catalog.Series,
      join_through: "series_genres",
      join_keys: [genre_id: :id, series_id: :id]
    )

    timestamps(type: :utc_datetime)
  end

  @doc "Changeset for creating or updating a genre."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(genre, attrs) do
    genre
    |> cast(attrs, [:name, :slug])
    |> validate_required([:name, :slug])
    |> unique_constraint(:name)
    |> unique_constraint(:slug)
  end
end

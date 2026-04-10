defmodule RpdReader.Catalog.SeriesSource do
  @moduledoc "Schema for a source URL associated with a series."

  use Ecto.Schema
  import Ecto.Changeset

  schema "series_sources" do
    field(:url, :string)
    field(:last_used_at, :utc_datetime)

    belongs_to(:series, RpdReader.Catalog.Series)

    timestamps(updated_at: false, type: :utc_datetime)
  end

  @doc "Changeset for inserting or updating a series source URL."
  @spec changeset(%__MODULE__{}, map()) :: Ecto.Changeset.t()
  def changeset(source, attrs) do
    source
    |> cast(attrs, [:url, :last_used_at, :series_id])
    |> validate_required([:url, :series_id])
    |> unique_constraint([:series_id, :url])
  end
end

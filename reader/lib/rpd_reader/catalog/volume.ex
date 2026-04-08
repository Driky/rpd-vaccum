defmodule RpdReader.Catalog.Volume do
  @moduledoc "Schema for a volume belonging to a volumed series."

  use Ecto.Schema
  import Ecto.Changeset

  schema "volumes" do
    field(:number, :integer)
    field(:title, :string)

    belongs_to(:series, RpdReader.Catalog.Series)

    timestamps(type: :utc_datetime)
  end

  @doc "Changeset for creating or updating a volume."
  @spec changeset(%__MODULE__{}, map()) :: Ecto.Changeset.t()
  def changeset(volume, attrs) do
    volume
    |> cast(attrs, [:number, :title, :series_id])
    |> validate_required([:number, :series_id])
    |> unique_constraint(:number, name: :volumes_series_id_number_index)
  end
end

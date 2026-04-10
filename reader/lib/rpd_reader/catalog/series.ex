defmodule RpdReader.Catalog.Series do
  @moduledoc "Schema for a series stored in the database."

  use Ecto.Schema
  import Ecto.Changeset

  @valid_formats ~w(flat volumed)
  @valid_sources ~w(scraped manual)

  schema "series" do
    field(:slug, :string)
    field(:title, :string)
    field(:format, :string)
    field(:synopsis, :string)
    field(:source, :string, default: "scraped")
    field(:pdf_processor, :string)

    has_many(:volumes, RpdReader.Catalog.Volume)
    has_many(:chapters, RpdReader.Catalog.Chapter)
    has_many(:sources, RpdReader.Catalog.SeriesSource)

    timestamps(type: :utc_datetime)
  end

  @doc "Changeset for creating or updating a series."
  @spec changeset(%__MODULE__{}, map()) :: Ecto.Changeset.t()
  def changeset(series, attrs) do
    series
    |> cast(attrs, [:slug, :title, :format, :synopsis, :source, :pdf_processor])
    |> validate_required([:slug, :title, :format])
    |> validate_inclusion(:format, @valid_formats,
      message: "must be one of: #{Enum.join(@valid_formats, ", ")}"
    )
    |> validate_inclusion(:source, @valid_sources,
      message: "must be one of: #{Enum.join(@valid_sources, ", ")}"
    )
    |> unique_constraint(:slug)
  end
end

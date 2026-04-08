defmodule RpdReader.Catalog.Chapter do
  @moduledoc "Schema for a chapter stored in the database."

  use Ecto.Schema
  import Ecto.Changeset

  @valid_sources ~w(scraped pdf manual)

  schema "chapters" do
    field(:global_number, :integer)
    field(:volume_number, :integer)
    field(:title, :string)
    field(:content, :string)
    field(:content_html, :string)
    field(:word_count, :integer, default: 0)
    field(:source, :string, default: "scraped")

    belongs_to(:series, RpdReader.Catalog.Series)
    belongs_to(:volume, RpdReader.Catalog.Volume)

    timestamps(type: :utc_datetime)
  end

  @doc "Changeset for creating or updating a chapter."
  @spec changeset(%__MODULE__{}, map()) :: Ecto.Changeset.t()
  def changeset(chapter, attrs) do
    chapter
    |> cast(attrs, [
      :global_number,
      :volume_number,
      :title,
      :content,
      :content_html,
      :word_count,
      :source,
      :series_id,
      :volume_id
    ])
    |> validate_required([:title, :content, :content_html, :series_id])
    |> validate_inclusion(:source, @valid_sources,
      message: "must be one of: #{Enum.join(@valid_sources, ", ")}"
    )
    |> unique_constraint([:series_id, :global_number])
    |> unique_constraint([:series_id, :volume_id, :volume_number])
  end
end

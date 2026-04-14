defmodule RpdReader.Scrapper.Schemas.ScrapeRawResult do
  @moduledoc "Ecto schema for raw HTTP fetch results."

  use Ecto.Schema
  import Ecto.Changeset

  @type t() :: %__MODULE__{}

  schema "scrape_raw_results" do
    field(:oban_job_id, :integer)
    field(:artifact_type, :string)
    field(:series_id, :id)
    field(:chapter_number, :integer)
    field(:adapter_module, :string)
    field(:url, :string)
    field(:raw_data, :binary)
    field(:fetched_at, :utc_datetime_usec)
  end

  @doc "Changeset for inserting a raw result."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(raw_result, attrs) do
    raw_result
    |> cast(attrs, [
      :oban_job_id,
      :artifact_type,
      :series_id,
      :chapter_number,
      :adapter_module,
      :url,
      :raw_data,
      :fetched_at
    ])
    |> validate_required([:artifact_type, :series_id, :adapter_module, :url, :fetched_at])
    |> validate_inclusion(:artifact_type, [
      "series_meta",
      "chapter_list",
      "chapter_content",
      "cover"
    ])
  end
end

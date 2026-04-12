defmodule RpdReader.Scrapper.Schemas.ScrapeParsedResult do
  @moduledoc "Ecto schema for structured parse results."

  use Ecto.Schema
  import Ecto.Changeset

  @type t() :: %__MODULE__{}

  schema "scrape_parsed_results" do
    field(:oban_job_id, :integer)
    field(:raw_result_id, :id)
    field(:parsed_data, :map)
    field(:parsed_at, :utc_datetime_usec)
  end

  @doc "Changeset for inserting a parsed result."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(parsed_result, attrs) do
    parsed_result
    |> cast(attrs, [:oban_job_id, :raw_result_id, :parsed_data, :parsed_at])
    |> validate_required([:raw_result_id, :parsed_data, :parsed_at])
  end
end

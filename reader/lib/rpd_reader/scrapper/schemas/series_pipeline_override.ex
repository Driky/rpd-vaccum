defmodule RpdReader.Scrapper.Schemas.SeriesPipelineOverride do
  @moduledoc """
  Ecto schema for per-(series, adapter) pipeline configuration overrides.

  Allows overriding the fetch backend or parse module for a specific series
  on a specific site adapter. Resolution priority (most specific wins):

  1. `(adapter_module, series_id)` — series + site override
  2. `(adapter_module, nil)` — site-wide default
  3. Adapter module's built-in defaults
  """

  use Ecto.Schema
  import Ecto.Changeset

  @type t() :: %__MODULE__{}

  schema "series_pipeline_overrides" do
    field(:adapter_module, :string)
    field(:series_id, :id)
    field(:fetch_backend, :string)
    field(:parse_module, :string)
    field(:opts, :map)

    timestamps(type: :utc_datetime)
  end

  @doc "Changeset for creating or updating a pipeline override."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(override, attrs) do
    override
    |> cast(attrs, [:adapter_module, :series_id, :fetch_backend, :parse_module, :opts])
    |> validate_required([:adapter_module])
    |> validate_inclusion(:fetch_backend, ["direct", "flaresolverr", nil])
    |> unique_constraint([:adapter_module, :series_id],
      name: :series_pipeline_overrides_adapter_series_unique
    )
  end
end

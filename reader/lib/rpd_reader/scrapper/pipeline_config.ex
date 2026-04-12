defmodule RpdReader.Scrapper.PipelineConfig do
  @moduledoc """
  Resolves per-(series, adapter) pipeline configuration at job run time.

  Queries `series_pipeline_overrides` and merges the most specific matching
  row with adapter-module defaults. Each field (`fetch_backend`, `parse_module`)
  is resolved independently: a `nil` value at one level falls through to the
  next.

  ## Resolution priority (most specific wins, per field)

  1. `(adapter_module, series_id)` — series + site override
  2. `(adapter_module, nil)` — site-wide default
  3. Adapter module's built-in defaults
  """

  import Ecto.Query

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.SeriesPipelineOverride

  @type resolved_config :: %{
          fetch_backend: :direct | :flaresolverr,
          parse_module: module()
        }

  @doc """
  Resolve pipeline config for a given series and adapter module.

  Returns a map with `:fetch_backend` and `:parse_module` fields, each resolved
  independently using the priority order above.
  """
  @spec resolve(integer() | nil, module()) :: resolved_config()
  def resolve(series_id, adapter_module) do
    adapter_str = to_string(adapter_module)

    overrides =
      from(o in SeriesPipelineOverride,
        where: o.adapter_module == ^adapter_str,
        where: is_nil(o.series_id) or o.series_id == ^(series_id || 0),
        order_by: [
          # series-specific row first (series_id non-nil sorts before nil)
          fragment("CASE WHEN ? IS NULL THEN 1 ELSE 0 END", o.series_id)
        ]
      )
      |> Repo.all()

    series_override =
      if series_id, do: Enum.find(overrides, &(&1.series_id == series_id)), else: nil

    site_default = Enum.find(overrides, &is_nil(&1.series_id))

    defaults = adapter_defaults(adapter_module)

    %{
      fetch_backend:
        resolve_field(:fetch_backend, series_override, site_default, defaults, &parse_backend/1),
      parse_module:
        resolve_field(:parse_module, series_override, site_default, defaults, &parse_module/1)
    }
  end

  defp resolve_field(field, series_override, site_default, defaults, parser) do
    value =
      get_field_value(series_override, field) ||
        get_field_value(site_default, field)

    if value do
      parser.(value)
    else
      Map.get(defaults, field)
    end
  end

  defp get_field_value(nil, _field), do: nil
  defp get_field_value(override, field), do: Map.get(override, field)

  defp parse_backend("direct"), do: :direct
  defp parse_backend("flaresolverr"), do: :flaresolverr
  defp parse_backend(other), do: String.to_existing_atom(other)

  defp parse_module(nil), do: nil

  defp parse_module(module_str) when is_binary(module_str) do
    # Module strings may be stored with or without the "Elixir." prefix
    mod =
      if String.starts_with?(module_str, "Elixir.") do
        module_str
      else
        "Elixir." <> module_str
      end

    String.to_existing_atom(mod)
  end

  @spec adapter_defaults(module()) :: map()
  defp adapter_defaults(RpdReader.Scrapper.Adapters.Rapid) do
    %{fetch_backend: :flaresolverr, parse_module: RpdReader.Scrapper.Adapters.Rapid}
  end

  defp adapter_defaults(RpdReader.Scrapper.Adapters.Madara) do
    %{fetch_backend: :direct, parse_module: RpdReader.Scrapper.Adapters.Madara}
  end

  defp adapter_defaults(other) do
    %{fetch_backend: :direct, parse_module: other}
  end
end

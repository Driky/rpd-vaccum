defmodule RpdReader.Scrapper.PipelineConfigTest do
  use RpdReader.DataCase, async: true

  import RpdReader.CatalogFixtures

  alias RpdReader.Repo
  alias RpdReader.Scrapper.PipelineConfig
  alias RpdReader.Scrapper.Schemas.SeriesPipelineOverride

  setup do
    series = series_fixture()
    {:ok, series: series}
  end

  describe "resolve/2" do
    test "returns adapter defaults when no overrides exist", %{series: series} do
      result = PipelineConfig.resolve(series.id, RpdReader.Scrapper.Adapters.Rapid)

      assert result.fetch_backend == :flaresolverr
      assert result.parse_module == RpdReader.Scrapper.Adapters.Rapid
    end

    test "site-default override used when no series-specific override", %{series: series} do
      insert_override(%{
        adapter_module: "RpdReader.Scrapper.Adapters.Madara",
        series_id: nil,
        fetch_backend: "direct",
        parse_module: nil
      })

      result = PipelineConfig.resolve(series.id, RpdReader.Scrapper.Adapters.Madara)

      assert result.fetch_backend == :direct
    end

    test "series+site override wins over site default", %{series: series} do
      insert_override(%{
        adapter_module: "RpdReader.Scrapper.Adapters.Rapid",
        series_id: nil,
        fetch_backend: "direct",
        parse_module: nil
      })

      insert_override(%{
        adapter_module: "RpdReader.Scrapper.Adapters.Rapid",
        series_id: series.id,
        fetch_backend: "flaresolverr",
        parse_module: nil
      })

      result = PipelineConfig.resolve(series.id, RpdReader.Scrapper.Adapters.Rapid)

      assert result.fetch_backend == :flaresolverr
    end

    test "fields resolved independently — nil at one level falls through", %{series: series} do
      # Series+site row: fetch_backend set, parse_module nil
      insert_override(%{
        adapter_module: "RpdReader.Scrapper.Adapters.Rapid",
        series_id: series.id,
        fetch_backend: "flaresolverr",
        parse_module: nil
      })

      # Site-default row: parse_module set, fetch_backend nil
      insert_override(%{
        adapter_module: "RpdReader.Scrapper.Adapters.Rapid",
        series_id: nil,
        fetch_backend: nil,
        parse_module: "Elixir.RpdReader.Scrapper.Adapters.Rapid"
      })

      result = PipelineConfig.resolve(series.id, RpdReader.Scrapper.Adapters.Rapid)

      # fetch_backend from series+site override
      assert result.fetch_backend == :flaresolverr
      # parse_module falls through to site default
      assert result.parse_module == RpdReader.Scrapper.Adapters.Rapid
    end

    test "nil series_id resolves using only site-default and adapter defaults" do
      result = PipelineConfig.resolve(nil, RpdReader.Scrapper.Adapters.Madara)

      assert result.fetch_backend == :direct
      assert result.parse_module == RpdReader.Scrapper.Adapters.Madara
    end
  end

  defp insert_override(attrs) do
    %SeriesPipelineOverride{}
    |> Ecto.Changeset.cast(attrs, [
      :adapter_module,
      :series_id,
      :fetch_backend,
      :parse_module
    ])
    |> Repo.insert!()
  end
end

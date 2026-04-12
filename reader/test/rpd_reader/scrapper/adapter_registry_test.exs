defmodule RpdReader.Scrapper.AdapterRegistryTest do
  use ExUnit.Case, async: true

  alias RpdReader.Scrapper.AdapterRegistry

  describe "for_url/1" do
    test "RAPID domain resolves to the Rapid adapter" do
      assert AdapterRegistry.for_url("https://rapd.io/series/some-series") ==
               RpdReader.Scrapper.Adapters.Rapid
    end

    test "webnoveltranslations.com resolves to the Madara adapter" do
      assert AdapterRegistry.for_url("https://webnoveltranslations.com/novel/some-slug/") ==
               RpdReader.Scrapper.Adapters.Madara
    end

    test "unknown domain falls back to the Rapid adapter" do
      assert AdapterRegistry.for_url("https://unknownsite.com/chapter/1") ==
               RpdReader.Scrapper.Adapters.Rapid
    end

    test "URL with path and query for known Madara domain resolves correctly" do
      assert AdapterRegistry.for_url(
               "https://webnoveltranslations.com/novel/the-reincarnated-assassin/?page=2"
             ) == RpdReader.Scrapper.Adapters.Madara
    end
  end
end

defmodule RpdReader.CatalogFixtures do
  @moduledoc "Test fixtures for the Catalog context (Series, Chapters, etc.)."

  alias RpdReader.Catalog.Series
  alias RpdReader.Repo

  @doc "Insert a series record with sensible defaults."
  def series_fixture(attrs \\ %{}) do
    defaults = %{
      slug: "test-series-#{System.unique_integer([:positive])}",
      title: "Test Series",
      format: "flat"
    }

    Repo.insert!(Series.changeset(%Series{}, Map.merge(defaults, attrs)))
  end
end

defmodule RpdReader.CatalogFixtures do
  @moduledoc "Test fixtures for the Catalog context (Series, Chapters, etc.)."

  alias RpdReader.Catalog.{Chapter, Series}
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

  @doc "Insert a flat chapter (no volume) for a series."
  def chapter_fixture(%Series{} = series, attrs \\ %{}) do
    defaults = %{
      "series_id" => series.id,
      "global_number" => System.unique_integer([:positive]),
      "title" => "Test Chapter",
      "content" => "content",
      "content_html" => "<p>content</p>"
    }

    string_attrs = Map.new(attrs, fn {k, v} -> {to_string(k), v} end)
    Repo.insert!(Chapter.changeset(%Chapter{}, Map.merge(defaults, string_attrs)))
  end
end

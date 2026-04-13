defmodule RpdReader.Scrapper.Workers.StoreSeriesMeta do
  @moduledoc """
  Oban worker that stores parsed series metadata into the catalog.

  Reads the `scrape_parsed_results` row for `parsed_result_id`, calls
  `Catalog.upsert_series/1` to update title/synopsis, then reconciles the
  `series_genres` join table (inserting new, removing stale). Genre rows in the
  `genres` table are never deleted — only join rows are removed.
  """

  use Oban.Worker, queue: :store, max_attempts: 1

  import Ecto.Query

  alias RpdReader.Catalog
  alias RpdReader.Catalog.{Genre, Series}
  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.ScrapeParsedResult

  @impl Oban.Worker
  def perform(%Oban.Job{args: args}) do
    series_id = args["series_id"]
    parsed_result_id = args["parsed_result_id"]

    parsed = Repo.get!(ScrapeParsedResult, parsed_result_id)
    data = parsed.parsed_data

    genre_names = Map.get(data, "genres", [])

    # Load series to get slug and fallback values
    series = Repo.get!(Series, series_id)

    title =
      case data["title"] do
        t when is_binary(t) and t != "" -> t
        _ -> series.title
      end

    synopsis = data["synopsis"]

    {:ok, _} = Catalog.upsert_series(%{slug: series.slug, title: title, synopsis: synopsis})

    reconcile_genres(series_id, genre_names)

    :ok
  end

  # ── Private helpers ──────────────────────────────────────────────────────────

  defp reconcile_genres(series_id, genre_names) do
    genre_ids = Enum.map(genre_names, &upsert_genre/1)

    # Current associations
    current_ids =
      Repo.all(
        from(sg in "series_genres", where: sg.series_id == ^series_id, select: sg.genre_id)
      )

    to_add = genre_ids -- current_ids
    to_remove = current_ids -- genre_ids

    # Insert new
    now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

    if to_add != [] do
      rows = Enum.map(to_add, &%{series_id: series_id, genre_id: &1})

      Repo.insert_all("series_genres", rows,
        on_conflict: :nothing,
        conflict_target: [:series_id, :genre_id]
      )
    end

    # Remove stale associations (not the genre rows themselves)
    if to_remove != [] do
      Repo.delete_all(
        from(sg in "series_genres",
          where: sg.series_id == ^series_id and sg.genre_id in ^to_remove
        )
      )
    end

    _ = now
    :ok
  end

  defp upsert_genre(name) do
    slug = slugify(name)

    {:ok, genre} =
      Repo.insert(
        Genre.changeset(%Genre{}, %{name: name, slug: slug}),
        on_conflict: [set: [name: name]],
        conflict_target: :slug,
        returning: true
      )

    genre.id
  end

  defp slugify(name) do
    name
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9]+/, "-")
    |> String.trim("-")
  end
end

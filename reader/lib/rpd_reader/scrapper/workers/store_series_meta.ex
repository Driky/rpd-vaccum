defmodule RpdReader.Scrapper.Workers.StoreSeriesMeta do
  @moduledoc """
  Oban worker that stores parsed series metadata into the catalog.

  Reads the `scrape_parsed_results` row for `parsed_result_id`, calls
  `Catalog.upsert_series/1` to update title/synopsis, then reconciles the
  `series_genres` join table (inserting new, removing stale). Genre rows in the
  `genres` table are never deleted — only join rows are removed.

  If the parsed data includes a `cover_url`, a `FetchCover` job is enqueued
  and recorded in `scrape_job_lineage`. This defers cover fetching until the
  correct absolute URL is known (avoiding the 403 that occurs when using the
  series page URL as a fallback).
  """

  use Oban.Worker, queue: :store, max_attempts: 1

  import Ecto.Query

  alias RpdReader.Catalog
  alias RpdReader.Catalog.{Genre, Series}
  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.{ScrapeParsedResult, ScrapeRawResult}
  alias RpdReader.Scrapper.Workers.FetchCover

  @impl Oban.Worker
  def perform(%Oban.Job{id: job_id, args: args}) do
    series_id = args["series_id"]
    parsed_result_id = args["parsed_result_id"]
    coordinator_job_id = args["coordinator_job_id"]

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

    RpdReader.Scrapper.WorkerHelper.log(
      job_id,
      "success",
      "[Series meta] Stored to catalog",
      coordinator_job_id
    )

    RpdReader.Scrapper.WorkerHelper.broadcast_series_list()
    maybe_enqueue_fetch_cover(job_id, series_id, parsed, data, coordinator_job_id)
    RpdReader.Scrapper.WorkerHelper.broadcast_state(job_id, :completed, coordinator_job_id)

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

  # Enqueues a FetchCover job if cover_url is present in the parsed data.
  # Records StoreSeriesMeta → FetchCover in scrape_job_lineage.
  @spec maybe_enqueue_fetch_cover(
          integer(),
          integer(),
          ScrapeParsedResult.t(),
          map(),
          integer() | nil
        ) :: :ok
  defp maybe_enqueue_fetch_cover(job_id, series_id, parsed, data, coordinator_job_id) do
    case data["cover_url"] do
      cover_url when is_binary(cover_url) and cover_url != "" ->
        raw = Repo.get!(ScrapeRawResult, parsed.raw_result_id)

        {:ok, fetch_cover_job} =
          FetchCover.new(%{
            "series_id" => series_id,
            "cover_url" => cover_url,
            "adapter_module" => raw.adapter_module,
            "coordinator_job_id" => coordinator_job_id
          })
          |> Oban.insert()

        now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

        Repo.insert_all(
          "scrape_job_lineage",
          [%{parent_job_id: job_id, child_job_id: fetch_cover_job.id, inserted_at: now}],
          on_conflict: :nothing
        )

        :ok

      _ ->
        :ok
    end
  end
end

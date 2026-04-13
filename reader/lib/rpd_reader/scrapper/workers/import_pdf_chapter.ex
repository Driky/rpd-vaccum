defmodule RpdReader.Scrapper.Workers.ImportPdfChapter do
  @moduledoc """
  Oban worker that imports a PDF file as a chapter via `PdfImporter`.

  Accepts job args:
  - `"series_id"` — integer (required)
  - `"global_number"` — integer (flat series; nil for volumed)
  - `"volume_id"` — integer (volumed series; nil for flat)
  - `"volume_number"` — integer (volumed series; nil for flat)
  - `"pdf_path"` — string path to a temp file (always deleted on completion)

  The worker calls `PdfImporter.import/2`, determines whether the chapter
  already exists, and calls `Catalog.create_chapter/3` or
  `Catalog.update_chapter/2` accordingly.  Logs each step via `WorkerHelper`,
  broadcasts `:completed` on success or `:discarded` on failure, and always
  deletes the temp file.
  """

  use Oban.Worker, queue: :pdf_import, max_attempts: 1

  import Ecto.Query

  alias RpdReader.Catalog
  alias RpdReader.Catalog.{Chapter, Series, Volume}
  alias RpdReader.PdfImporter
  alias RpdReader.Repo
  alias RpdReader.Scrapper.WorkerHelper

  @impl Oban.Worker
  @spec perform(Oban.Job.t()) :: :ok | {:error, term()}
  def perform(%Oban.Job{id: job_id, args: args}) do
    series_id = args["series_id"]
    global_number = args["global_number"]
    volume_id = args["volume_id"]
    volume_number = args["volume_number"]
    pdf_path = args["pdf_path"]

    try do
      WorkerHelper.log(
        job_id,
        "info",
        "ImportPdfChapter: starting import for series #{series_id}"
      )

      series = Repo.get!(Series, series_id)
      volume = if volume_id, do: Repo.get!(Volume, volume_id), else: nil

      case PdfImporter.import(series, pdf_path) do
        {:ok, attrs} ->
          WorkerHelper.log(job_id, "info", "ImportPdfChapter: storing chapter «#{attrs.title}»")

          existing = find_existing(series_id, global_number, volume_id, volume_number)

          chapter_attrs =
            if volume do
              Map.put(attrs, :volume_number, volume_number)
            else
              Map.put(attrs, :global_number, global_number)
            end

          result =
            if existing do
              Catalog.update_chapter(existing, attrs)
            else
              Catalog.create_chapter(series, volume, chapter_attrs)
            end

          case result do
            {:ok, _chapter} ->
              WorkerHelper.log(job_id, "info", "ImportPdfChapter: done")
              WorkerHelper.broadcast_state(job_id, :completed)
              :ok

            {:error, reason} ->
              WorkerHelper.log(
                job_id,
                "error",
                "ImportPdfChapter: failed to save — #{inspect(reason)}"
              )

              WorkerHelper.broadcast_state(job_id, :discarded)
              {:error, reason}
          end

        {:error, reason} ->
          WorkerHelper.log(
            job_id,
            "error",
            "ImportPdfChapter: extraction failed — #{inspect(reason)}"
          )

          WorkerHelper.broadcast_state(job_id, :discarded)
          {:error, reason}
      end
    after
      File.rm(pdf_path)
    end
  end

  # ── Private helpers ───────────────────────────────────────────────────────

  @spec find_existing(integer(), integer() | nil, integer() | nil, integer() | nil) ::
          Chapter.t() | nil
  defp find_existing(series_id, global_number, nil, _volume_number)
       when not is_nil(global_number) do
    Repo.one(
      from(c in Chapter,
        where: c.series_id == ^series_id and c.global_number == ^global_number
      )
    )
  end

  defp find_existing(series_id, nil, volume_id, volume_number)
       when not is_nil(volume_id) and not is_nil(volume_number) do
    Repo.one(
      from(c in Chapter,
        where:
          c.series_id == ^series_id and
            c.volume_id == ^volume_id and
            c.volume_number == ^volume_number
      )
    )
  end

  defp find_existing(_series_id, _global_number, _volume_id, _volume_number), do: nil
end

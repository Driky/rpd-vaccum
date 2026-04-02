defmodule RpdReader.Reading do
  @moduledoc "Context for tracking per-user chapter reading progress."

  import Ecto.Query, warn: false

  alias RpdReader.Reading.ReadChapter
  alias RpdReader.Repo

  @doc """
  Marks a chapter as read for the given user.

  Uses an upsert so calling this multiple times is idempotent.
  """
  @spec mark_read(integer(), String.t(), integer()) :: :ok
  def mark_read(user_id, series_slug, chapter_number) do
    now = DateTime.utc_now(:second)

    %ReadChapter{}
    |> ReadChapter.changeset(%{
      user_id: user_id,
      series_slug: series_slug,
      chapter_number: chapter_number,
      read_at: now
    })
    |> Repo.insert!(
      on_conflict: :nothing,
      conflict_target: [:user_id, :series_slug, :chapter_number]
    )

    :ok
  end

  @doc """
  Removes the read marker for a chapter.
  """
  @spec mark_unread(integer(), String.t(), integer()) :: :ok
  def mark_unread(user_id, series_slug, chapter_number) do
    Repo.delete_all(
      from(rc in ReadChapter,
        where:
          rc.user_id == ^user_id and
            rc.series_slug == ^series_slug and
            rc.chapter_number == ^chapter_number
      )
    )

    :ok
  end

  @doc """
  Returns a MapSet of chapter numbers that have been read by the user for a series.
  """
  @spec list_read_numbers(integer(), String.t()) :: MapSet.t(integer())
  def list_read_numbers(user_id, series_slug) do
    Repo.all(
      from(rc in ReadChapter,
        where: rc.user_id == ^user_id and rc.series_slug == ^series_slug,
        select: rc.chapter_number
      )
    )
    |> MapSet.new()
  end

  @doc """
  Returns the slugs of the last `limit` series that the user has read at least one
  chapter of, ordered by most-recently-read first.
  """
  @spec recently_read_series(integer(), pos_integer()) :: [String.t()]
  def recently_read_series(user_id, limit \\ 4) do
    Repo.all(
      from(rc in ReadChapter,
        where: rc.user_id == ^user_id,
        group_by: rc.series_slug,
        order_by: [desc: max(rc.read_at)],
        select: rc.series_slug,
        limit: ^limit
      )
    )
  end

  @doc """
  Deletes all read-progress records for a series.

  Called when a series is deleted so no orphaned rows remain.
  """
  @spec delete_series_progress(String.t()) :: :ok
  def delete_series_progress(series_slug) do
    Repo.delete_all(from(rc in ReadChapter, where: rc.series_slug == ^series_slug))
    :ok
  end

  @doc """
  Returns the next chapter number to read: the chapter immediately after the
  highest-numbered read chapter, or 1 if none has been read.
  """
  @spec next_to_read(integer(), String.t()) :: integer()
  def next_to_read(user_id, series_slug) do
    max_read =
      Repo.one(
        from(rc in ReadChapter,
          where: rc.user_id == ^user_id and rc.series_slug == ^series_slug,
          select: max(rc.chapter_number)
        )
      )

    if max_read, do: max_read + 1, else: 1
  end
end

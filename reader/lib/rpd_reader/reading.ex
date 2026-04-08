defmodule RpdReader.Reading do
  @moduledoc "Context for tracking per-user chapter reading progress."

  import Ecto.Query, warn: false

  alias RpdReader.Catalog.Series
  alias RpdReader.Reading.ReadChapter
  alias RpdReader.Repo

  @doc """
  Marks a chapter as read for the given user.

  Uses an upsert so calling this multiple times is idempotent.
  """
  @spec mark_read(integer(), integer(), integer()) :: :ok
  def mark_read(user_id, series_id, global_number) do
    now = DateTime.utc_now(:second)

    %ReadChapter{}
    |> ReadChapter.changeset(%{
      user_id: user_id,
      series_id: series_id,
      global_number: global_number,
      read_at: now
    })
    |> Repo.insert!(
      on_conflict: :nothing,
      conflict_target: [:user_id, :series_id, :global_number]
    )

    :ok
  end

  @doc """
  Removes the read marker for a chapter.
  """
  @spec mark_unread(integer(), integer(), integer()) :: :ok
  def mark_unread(user_id, series_id, global_number) do
    Repo.delete_all(
      from(rc in ReadChapter,
        where:
          rc.user_id == ^user_id and
            rc.series_id == ^series_id and
            rc.global_number == ^global_number
      )
    )

    :ok
  end

  @doc """
  Returns a MapSet of global chapter numbers that have been read by the user for a series.
  """
  @spec list_read_numbers(integer(), integer()) :: MapSet.t(integer())
  def list_read_numbers(user_id, series_id) do
    Repo.all(
      from(rc in ReadChapter,
        where: rc.user_id == ^user_id and rc.series_id == ^series_id,
        select: rc.global_number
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
        join: s in Series,
        on: rc.series_id == s.id,
        where: rc.user_id == ^user_id,
        group_by: s.slug,
        order_by: [desc: max(rc.read_at)],
        select: s.slug,
        limit: ^limit
      )
    )
  end

  @doc """
  Deletes all read-progress records for a series.

  Called when a series is deleted so no orphaned rows remain.
  """
  @spec delete_series_progress(integer()) :: :ok
  def delete_series_progress(series_id) do
    Repo.delete_all(from(rc in ReadChapter, where: rc.series_id == ^series_id))
    :ok
  end

  @doc """
  Returns the next chapter number to read: the chapter immediately after the
  highest-numbered read chapter, or 1 if none has been read.
  """
  @spec next_to_read(integer(), integer()) :: integer()
  def next_to_read(user_id, series_id) do
    max_read =
      Repo.one(
        from(rc in ReadChapter,
          where: rc.user_id == ^user_id and rc.series_id == ^series_id,
          select: max(rc.global_number)
        )
      )

    if max_read, do: max_read + 1, else: 1
  end
end

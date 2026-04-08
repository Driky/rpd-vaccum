defmodule RpdReader.Reading do
  @moduledoc "Context for tracking per-user chapter reading progress."

  import Ecto.Query, warn: false

  alias RpdReader.Catalog.{Chapter, Series}
  alias RpdReader.Reading.ReadChapter
  alias RpdReader.Repo

  @doc """
  Marks a chapter as read for the given user.

  Uses an upsert so calling this multiple times is idempotent.
  """
  @spec mark_read(integer(), integer()) :: :ok
  def mark_read(user_id, chapter_id) do
    now = DateTime.utc_now(:second)

    %ReadChapter{}
    |> ReadChapter.changeset(%{
      user_id: user_id,
      chapter_id: chapter_id,
      read_at: now
    })
    |> Repo.insert!(
      on_conflict: :nothing,
      conflict_target: [:user_id, :chapter_id]
    )

    :ok
  end

  @doc """
  Removes the read marker for a chapter.
  """
  @spec mark_unread(integer(), integer()) :: :ok
  def mark_unread(user_id, chapter_id) do
    Repo.delete_all(
      from(rc in ReadChapter,
        where: rc.user_id == ^user_id and rc.chapter_id == ^chapter_id
      )
    )

    :ok
  end

  @doc """
  Returns a MapSet of chapter IDs that have been read by the user for a series.
  """
  @spec list_read_chapter_ids(integer(), integer()) :: MapSet.t(integer())
  def list_read_chapter_ids(user_id, series_id) do
    Repo.all(
      from(rc in ReadChapter,
        join: c in Chapter,
        on: rc.chapter_id == c.id,
        where: rc.user_id == ^user_id and c.series_id == ^series_id,
        select: rc.chapter_id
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
        join: c in Chapter,
        on: rc.chapter_id == c.id,
        join: s in Series,
        on: c.series_id == s.id,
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
  The FK cascade on chapter_id also handles this automatically.
  """
  @spec delete_series_progress(integer()) :: :ok
  def delete_series_progress(series_id) do
    Repo.delete_all(
      from(rc in ReadChapter,
        join: c in Chapter,
        on: rc.chapter_id == c.id,
        where: c.series_id == ^series_id
      )
    )

    :ok
  end

  @doc """
  Returns the address of the next chapter to read.

  For flat series, returns `%{volume: nil, number: n}` where `n` is one past
  the highest-numbered read chapter's global_number, or the first chapter number
  if none have been read.

  For volumed series, returns `%{volume: vol, number: ch}` for the first
  unread chapter in DB order (volume ASC, chapter ASC), or the first chapter
  if all are read or none exist.
  """
  @spec next_to_read(integer(), integer()) :: %{volume: integer() | nil, number: integer()}
  def next_to_read(user_id, series_id) do
    series = Repo.get!(Series, series_id)

    case series.format do
      "flat" -> next_to_read_flat(user_id, series_id)
      _ -> next_to_read_volumed(user_id, series_id)
    end
  end

  # ── Private ───────────────────────────────────────────────────────────────

  @spec next_to_read_flat(integer(), integer()) :: %{volume: nil, number: integer()}
  defp next_to_read_flat(user_id, series_id) do
    max_read_global =
      Repo.one(
        from(rc in ReadChapter,
          join: c in Chapter,
          on: rc.chapter_id == c.id,
          where: rc.user_id == ^user_id and c.series_id == ^series_id,
          select: max(c.global_number)
        )
      )

    if max_read_global do
      %{volume: nil, number: max_read_global + 1}
    else
      first =
        Repo.one(
          from(c in Chapter,
            where: c.series_id == ^series_id,
            order_by: [asc: c.global_number],
            select: c.global_number,
            limit: 1
          )
        )

      %{volume: nil, number: first || 1}
    end
  end

  @spec next_to_read_volumed(integer(), integer()) ::
          %{volume: integer(), number: integer()} | %{volume: nil, number: integer()}
  defp next_to_read_volumed(user_id, series_id) do
    read_ids = list_read_chapter_ids(user_id, series_id)

    first_unread =
      Repo.one(
        from(c in Chapter,
          join: v in assoc(c, :volume),
          where: c.series_id == ^series_id and c.id not in ^MapSet.to_list(read_ids),
          order_by: [asc: v.number, asc: c.volume_number],
          select: %{volume: v.number, number: c.volume_number},
          limit: 1
        )
      )

    if first_unread do
      first_unread
    else
      # All chapters read or no unread — point to the first chapter
      Repo.one(
        from(c in Chapter,
          join: v in assoc(c, :volume),
          where: c.series_id == ^series_id,
          order_by: [asc: v.number, asc: c.volume_number],
          select: %{volume: v.number, number: c.volume_number},
          limit: 1
        )
      ) || %{volume: nil, number: 1}
    end
  end
end

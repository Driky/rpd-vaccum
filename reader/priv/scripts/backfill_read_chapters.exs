#!/usr/bin/env elixir
# Backfill read_chapters from the legacy SQLite database.
#
# Usage (from reader/ directory):
#   SQLITE_PATH=/path/to/rpd_reader.db mix run priv/scripts/backfill_read_chapters.exs
#
# Environment variables required:
#   SQLITE_PATH   — absolute path to the SQLite database file
#   DATABASE_URL  — Postgres connection URL (read by Application config)
#
# The script is idempotent: it upserts on (user_id, chapter_id) conflict and
# can be re-run safely without creating duplicates.

sqlite_path = System.get_env("SQLITE_PATH")

unless sqlite_path do
  IO.puts(:stderr, """
  ERROR: SQLITE_PATH environment variable is not set.

  Usage:
    SQLITE_PATH=/path/to/rpd_reader.db mix run priv/scripts/backfill_read_chapters.exs
  """)

  System.halt(1)
end

unless File.exists?(sqlite_path) do
  IO.puts(:stderr, "ERROR: SQLite database file not found: #{sqlite_path}")
  System.halt(1)
end

alias Ecto.Adapters.SQL
alias RpdReader.Repo

IO.puts("=== Backfill read_chapters ===")
IO.puts("Source: #{sqlite_path}")
IO.puts("")

{:ok, db} = Exqlite.Sqlite3.open(sqlite_path)

# Read all read_chapters rows from SQLite
{:ok, stmt} = Exqlite.Sqlite3.prepare(db, "SELECT id, user_id, chapter_id, read_at, inserted_at, updated_at FROM read_chapters")
{:ok, columns} = Exqlite.Sqlite3.columns(db, stmt)

rows =
  Stream.unfold(db, fn db ->
    case Exqlite.Sqlite3.step(db, stmt) do
      {:row, values} -> {Enum.zip(columns, values) |> Map.new(), db}
      :done -> nil
    end
  end)
  |> Enum.to_list()

:ok = Exqlite.Sqlite3.release(db, stmt)
:ok = Exqlite.Sqlite3.close(db)

sqlite_count = length(rows)
IO.puts("Found #{sqlite_count} read_chapters rows in SQLite")

parse_dt = fn
  nil -> nil
  s when is_binary(s) ->
    case NaiveDateTime.from_iso8601(s) do
      {:ok, ndt} -> ndt
      _ ->
        case DateTime.from_iso8601(s) do
          {:ok, dt, _} -> DateTime.to_naive(dt)
          _ -> nil
        end
    end
end

now = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_naive()

inserted = Enum.reduce(rows, 0, fn row, acc ->
  result = SQL.query(
    Repo,
    """
    INSERT INTO read_chapters (id, user_id, chapter_id, read_at, inserted_at, updated_at)
    VALUES ($1, $2, $3, $4, $5, $6)
    ON CONFLICT (user_id, chapter_id) DO UPDATE SET
      read_at = EXCLUDED.read_at,
      updated_at = EXCLUDED.updated_at
    """,
    [
      row["id"],
      row["user_id"],
      row["chapter_id"],
      parse_dt.(row["read_at"]) || now,
      parse_dt.(row["inserted_at"]) || now,
      parse_dt.(row["updated_at"]) || now
    ]
  )

  case result do
    {:ok, _} -> acc + 1
    {:error, err} ->
      IO.puts(:stderr, "  WARN: skipped row id=#{row["id"]}: #{inspect(err)}")
      acc
  end
end)

%{rows: [[pg_count]]} = SQL.query!(Repo, "SELECT count(*) FROM read_chapters", [])

IO.puts("Inserted/updated: #{inserted}/#{sqlite_count}")
IO.puts("Postgres read_chapters total: #{pg_count}")

if pg_count >= sqlite_count do
  IO.puts("✓ All rows present in Postgres")
else
  IO.puts("⚠ Postgres count (#{pg_count}) is less than SQLite count (#{sqlite_count}) — check warnings above")
end

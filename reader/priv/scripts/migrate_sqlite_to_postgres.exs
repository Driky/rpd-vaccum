#!/usr/bin/env elixir
# SQLite → Postgres migration script
#
# Usage (from reader/ directory):
#   SQLITE_PATH=/path/to/rpd_reader.db mix run priv/scripts/migrate_sqlite_to_postgres.exs
#
# Environment variables required:
#   SQLITE_PATH   — absolute path to the SQLite database file
#   DATABASE_URL  — Postgres connection URL (read by Application config)
#
# The script is idempotent: all upserts use on_conflict semantics and can be
# re-run safely against the same source. It does NOT migrate scrapper tables
# (scrape_raw_results, scrape_parsed_results, etc.) — those are Postgres-only.

sqlite_path = System.get_env("SQLITE_PATH")

unless sqlite_path do
  IO.puts(:stderr, """
  ERROR: SQLITE_PATH environment variable is not set.

  Usage:
    SQLITE_PATH=/path/to/rpd_reader.db mix run priv/scripts/migrate_sqlite_to_postgres.exs
  """)

  System.halt(1)
end

unless File.exists?(sqlite_path) do
  IO.puts(:stderr, "ERROR: SQLite database file not found: #{sqlite_path}")
  System.halt(1)
end

# DATABASE_URL override is handled in config/runtime.exs (evaluated before the
# application starts). Setting it here via Application.put_env would be too late
# because `mix run` starts the full application — including the Repo — before
# script code runs. runtime.exs is the correct hook point.

# Ensure the app (and Repo) is started
Application.ensure_all_started(:rpd_reader)

alias Ecto.Adapters.SQL
alias RpdReader.Repo

# Run Ecto schema migrations so all tables exist before we populate them.
# Idempotent: already-applied migrations are skipped.
Ecto.Migrator.run(
  Repo,
  Application.app_dir(:rpd_reader, "priv/repo/migrations"),
  :up,
  all: true,
  log_migrations_sql: false
)

IO.puts("=== SQLite → Postgres migration ===")
IO.puts("Source: #{sqlite_path}")
IO.puts("")

# ── SQLite helpers ──────────────────────────────────────────────────────────

# Open the SQLite database
{:ok, db} = Exqlite.Sqlite3.open(sqlite_path)

defmodule SqliteHelper do
  @doc "Execute a SELECT query and return rows as list of maps with string keys."
  def query_all(db, sql) do
    {:ok, stmt} = Exqlite.Sqlite3.prepare(db, sql)
    {:ok, columns} = Exqlite.Sqlite3.columns(db, stmt)
    rows = collect_rows(db, stmt, columns, [])
    :ok = Exqlite.Sqlite3.release(db, stmt)
    rows
  end

  @doc "Count rows from a SQLite table."
  def count(db, table) do
    [%{"count(*)" => n}] = query_all(db, "SELECT count(*) FROM #{table}")
    n
  end

  defp collect_rows(db, stmt, columns, acc) do
    case Exqlite.Sqlite3.step(db, stmt) do
      {:row, values} ->
        row = Enum.zip(columns, values) |> Map.new()
        collect_rows(db, stmt, columns, [row | acc])

      :done ->
        Enum.reverse(acc)
    end
  end
end

# ── Postgres helpers ─────────────────────────────────────────────────────────

defmodule PgHelper do
  @doc "Count rows in a Postgres table."
  def count(table) do
    %{rows: [[n]]} = SQL.query!(RpdReader.Repo, "SELECT count(*) FROM #{table}", [])
    n
  end
end

# ── Migration functions ──────────────────────────────────────────────────────

defmodule Migrator do
  def migrate_app_settings(db) do
    IO.puts("→ app_settings")
    rows = SqliteHelper.query_all(db, "SELECT key, value FROM app_settings")
    sqlite_count = length(rows)

    Enum.each(rows, fn %{"key" => key, "value" => value} ->
      SQL.query!(
        Repo,
        """
        INSERT INTO app_settings (key, value)
        VALUES ($1, $2)
        ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value
        """,
        [key, value]
      )
    end)

    pg_count = PgHelper.count("app_settings")
    print_summary("app_settings", sqlite_count, pg_count)
    :ok
  end

  def migrate_series(db) do
    IO.puts("→ series")
    rows = SqliteHelper.query_all(db, "SELECT * FROM series")
    sqlite_count = length(rows)

    now = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_naive()

    Enum.each(rows, fn row ->
      SQL.query!(
        Repo,
        """
        INSERT INTO series (id, slug, title, format, synopsis, source, pdf_processor, inserted_at, updated_at)
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
        ON CONFLICT (id) DO UPDATE SET
          slug = EXCLUDED.slug,
          title = EXCLUDED.title,
          synopsis = EXCLUDED.synopsis,
          updated_at = EXCLUDED.updated_at
        """,
        [
          row["id"],
          row["slug"],
          row["title"],
          row["format"] || "flat",
          row["synopsis"],
          row["source"] || "scraped",
          row["pdf_processor"],
          parse_dt(row["inserted_at"]) || now,
          parse_dt(row["updated_at"]) || now
        ]
      )
    end)

    pg_count = PgHelper.count("series")
    print_summary("series", sqlite_count, pg_count)
    :ok
  end

  def migrate_volumes(db) do
    IO.puts("→ volumes")
    rows = SqliteHelper.query_all(db, "SELECT * FROM volumes")
    sqlite_count = length(rows)

    now = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_naive()

    Enum.each(rows, fn row ->
      SQL.query!(
        Repo,
        """
        INSERT INTO volumes (id, series_id, number, title, inserted_at, updated_at)
        VALUES ($1, $2, $3, $4, $5, $6)
        ON CONFLICT (id) DO UPDATE SET
          number = EXCLUDED.number,
          title = EXCLUDED.title,
          updated_at = EXCLUDED.updated_at
        """,
        [
          row["id"],
          row["series_id"],
          row["number"],
          row["title"],
          parse_dt(row["inserted_at"]) || now,
          parse_dt(row["updated_at"]) || now
        ]
      )
    end)

    pg_count = PgHelper.count("volumes")
    print_summary("volumes", sqlite_count, pg_count)
    :ok
  end

  def migrate_chapters(db) do
    IO.puts("→ chapters")
    rows = SqliteHelper.query_all(db, "SELECT * FROM chapters")
    sqlite_count = length(rows)

    now = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_naive()

    Enum.each(rows, fn row ->
      SQL.query!(
        Repo,
        """
        INSERT INTO chapters (id, series_id, volume_id, global_number, volume_number,
                              title, content, content_html, word_count, source,
                              inserted_at, updated_at)
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)
        ON CONFLICT (id) DO UPDATE SET
          title = EXCLUDED.title,
          content = EXCLUDED.content,
          content_html = EXCLUDED.content_html,
          word_count = EXCLUDED.word_count,
          updated_at = EXCLUDED.updated_at
        """,
        [
          row["id"],
          row["series_id"],
          row["volume_id"],
          row["global_number"],
          row["volume_number"],
          row["title"],
          row["content"] || "",
          row["content_html"] || "",
          row["word_count"] || 0,
          row["source"] || "scraped",
          parse_dt(row["inserted_at"]) || now,
          parse_dt(row["updated_at"]) || now
        ]
      )
    end)

    pg_count = PgHelper.count("chapters")
    print_summary("chapters", sqlite_count, pg_count)
    :ok
  end

  def migrate_series_sources(db) do
    IO.puts("→ series_sources")
    rows = SqliteHelper.query_all(db, "SELECT * FROM series_sources")
    sqlite_count = length(rows)

    now = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_naive()

    Enum.each(rows, fn row ->
      SQL.query!(
        Repo,
        """
        INSERT INTO series_sources (id, series_id, url, last_used_at, inserted_at)
        VALUES ($1, $2, $3, $4, $5)
        ON CONFLICT (id) DO UPDATE SET
          last_used_at = EXCLUDED.last_used_at
        """,
        [
          row["id"],
          row["series_id"],
          row["url"],
          parse_dt(row["last_used_at"]),
          parse_dt(row["inserted_at"]) || now
        ]
      )
    end)

    pg_count = PgHelper.count("series_sources")
    print_summary("series_sources", sqlite_count, pg_count)
    :ok
  end

  def migrate_users(db) do
    IO.puts("→ users")
    rows = SqliteHelper.query_all(db, "SELECT * FROM users")
    sqlite_count = length(rows)

    now = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_naive()

    Enum.each(rows, fn row ->
      SQL.query!(
        Repo,
        """
        INSERT INTO users (id, email, hashed_password, confirmed_at, is_admin, inserted_at, updated_at)
        VALUES ($1, $2, $3, $4, $5, $6, $7)
        ON CONFLICT (id) DO UPDATE SET
          email = EXCLUDED.email,
          hashed_password = EXCLUDED.hashed_password,
          confirmed_at = EXCLUDED.confirmed_at,
          is_admin = EXCLUDED.is_admin,
          updated_at = EXCLUDED.updated_at
        """,
        [
          row["id"],
          row["email"],
          row["hashed_password"],
          parse_dt(row["confirmed_at"]),
          coerce_bool(row["is_admin"]),
          parse_dt(row["inserted_at"]) || now,
          parse_dt(row["updated_at"]) || now
        ]
      )
    end)

    pg_count = PgHelper.count("users")
    print_summary("users", sqlite_count, pg_count)
    :ok
  end

  def migrate_users_tokens(db) do
    IO.puts("→ users_tokens")
    rows = SqliteHelper.query_all(db, "SELECT * FROM users_tokens")
    sqlite_count = length(rows)

    now = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_naive()

    Enum.each(rows, fn row ->
      token = decode_blob(row["token"])

      SQL.query!(
        Repo,
        """
        INSERT INTO users_tokens (id, user_id, token, context, sent_to, authenticated_at, inserted_at)
        VALUES ($1, $2, $3, $4, $5, $6, $7)
        ON CONFLICT (id) DO NOTHING
        """,
        [
          row["id"],
          row["user_id"],
          token,
          row["context"],
          row["sent_to"],
          parse_dt(row["authenticated_at"]),
          parse_dt(row["inserted_at"]) || now
        ]
      )
    end)

    pg_count = PgHelper.count("users_tokens")
    print_summary("users_tokens", sqlite_count, pg_count)
    :ok
  end

  def migrate_read_chapters(db) do
    IO.puts("→ read_chapters")
    rows = SqliteHelper.query_all(db, "SELECT * FROM read_chapters")
    sqlite_count = length(rows)

    now = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_naive()

    Enum.each(rows, fn row ->
      SQL.query!(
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
          parse_dt(row["read_at"]) || now,
          parse_dt(row["inserted_at"]) || now,
          parse_dt(row["updated_at"]) || now
        ]
      )
    end)

    pg_count = PgHelper.count("read_chapters")
    print_summary("read_chapters", sqlite_count, pg_count)
    :ok
  end

  def migrate_user_passkeys(db) do
    IO.puts("→ user_passkeys")
    rows = SqliteHelper.query_all(db, "SELECT * FROM user_passkeys")
    sqlite_count = length(rows)

    now = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_naive()

    Enum.each(rows, fn row ->
      credential_id = decode_blob(row["credential_id"])
      public_key = decode_blob(row["public_key"])

      SQL.query!(
        Repo,
        """
        INSERT INTO user_passkeys (id, user_id, credential_id, public_key, sign_count, label, inserted_at, updated_at)
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
        ON CONFLICT (id) DO UPDATE SET
          sign_count = EXCLUDED.sign_count,
          label = EXCLUDED.label,
          updated_at = EXCLUDED.updated_at
        """,
        [
          row["id"],
          row["user_id"],
          credential_id,
          public_key,
          row["sign_count"] || 0,
          row["label"] || "Passkey",
          parse_dt(row["inserted_at"]) || now,
          parse_dt(row["updated_at"]) || now
        ]
      )
    end)

    pg_count = PgHelper.count("user_passkeys")
    print_summary("user_passkeys", sqlite_count, pg_count)
    :ok
  end

  defp parse_dt(nil), do: nil
  defp parse_dt(s) when is_binary(s) do
    case NaiveDateTime.from_iso8601(s) do
      {:ok, ndt} -> ndt
      _ ->
        case DateTime.from_iso8601(s) do
          {:ok, dt, _} -> DateTime.to_naive(dt)
          _ -> nil
        end
    end
  end

  defp coerce_bool(nil), do: false
  defp coerce_bool(0), do: false
  defp coerce_bool(1), do: true
  defp coerce_bool(v) when is_boolean(v), do: v

  defp decode_blob(nil), do: nil
  defp decode_blob(b) when is_binary(b), do: b

  defp print_summary(table, sqlite_count, pg_count) do
    status = if sqlite_count == pg_count, do: "✓", else: "⚠"
    IO.puts("   #{status} #{table}: #{sqlite_count} SQLite → #{pg_count} Postgres")
  end
end

# ── Run migrations ───────────────────────────────────────────────────────────

tables_in_sqlite =
  SqliteHelper.query_all(db, "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'")
  |> Enum.map(& &1["name"])

IO.puts("SQLite tables found: #{Enum.join(tables_in_sqlite, ", ")}")
IO.puts("")

# Order matters: parents before children (FK constraints)
if "app_settings" in tables_in_sqlite, do: Migrator.migrate_app_settings(db)
if "series" in tables_in_sqlite, do: Migrator.migrate_series(db)
if "volumes" in tables_in_sqlite, do: Migrator.migrate_volumes(db)
if "series_sources" in tables_in_sqlite, do: Migrator.migrate_series_sources(db)
if "chapters" in tables_in_sqlite, do: Migrator.migrate_chapters(db)
if "users" in tables_in_sqlite, do: Migrator.migrate_users(db)
if "users_tokens" in tables_in_sqlite, do: Migrator.migrate_users_tokens(db)
if "user_passkeys" in tables_in_sqlite, do: Migrator.migrate_user_passkeys(db)
if "read_chapters" in tables_in_sqlite, do: Migrator.migrate_read_chapters(db)

:ok = Exqlite.Sqlite3.close(db)

IO.puts("")
IO.puts("=== Migration complete ===")

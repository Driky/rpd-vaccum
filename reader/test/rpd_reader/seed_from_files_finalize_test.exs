defmodule RpdReader.SeedFromFiles.FinalizeTest do
  use RpdReader.DataCase

  alias RpdReader.Catalog.Series
  alias RpdReader.Repo
  alias RpdReader.SeedFromFiles

  # Insert a series and an old-style read_chapter row (series_slug, chapter_number)
  defp setup_legacy_read_chapter do
    series =
      Repo.insert!(
        Series.changeset(%Series{}, %{slug: "legacy-series", title: "Legacy", format: "flat"})
      )

    user =
      Repo.insert!(%RpdReader.Accounts.User{
        email: "user#{System.unique_integer()}@example.com",
        confirmed_at: DateTime.utc_now(:second)
      })

    # Insert using raw SQL to bypass the new changeset validation
    Ecto.Adapters.SQL.query!(
      Repo,
      """
      INSERT INTO read_chapters (user_id, series_slug, chapter_number, series_id, global_number, read_at, inserted_at, updated_at)
      VALUES (?, ?, ?, NULL, NULL, ?, ?, ?)
      """,
      [
        user.id,
        "legacy-series",
        3,
        DateTime.utc_now(:second),
        DateTime.utc_now(:second),
        DateTime.utc_now(:second)
      ]
    )

    {series, user}
  end

  describe "finalize_read_chapters/0" do
    test "backfills series_id from series_slug" do
      {series, _user} = setup_legacy_read_chapter()

      SeedFromFiles.finalize_read_chapters()

      # Confirm series_id was set
      result =
        Ecto.Adapters.SQL.query!(
          Repo,
          "SELECT series_id FROM read_chapters WHERE series_id = ?",
          [series.id]
        )

      assert length(result.rows) == 1
    end

    test "backfills global_number from chapter_number" do
      {series, _user} = setup_legacy_read_chapter()

      SeedFromFiles.finalize_read_chapters()

      result =
        Ecto.Adapters.SQL.query!(
          Repo,
          "SELECT global_number FROM read_chapters WHERE series_id = ?",
          [series.id]
        )

      assert [[3]] = result.rows
    end

    test "drops series_slug column after finalization" do
      setup_legacy_read_chapter()
      SeedFromFiles.finalize_read_chapters()

      columns = get_column_names("read_chapters")
      refute "series_slug" in columns
    end

    test "drops chapter_number column after finalization" do
      setup_legacy_read_chapter()
      SeedFromFiles.finalize_read_chapters()

      columns = get_column_names("read_chapters")
      refute "chapter_number" in columns
    end

    test "is idempotent — running twice does not error" do
      setup_legacy_read_chapter()
      SeedFromFiles.finalize_read_chapters()
      # Second run should be a no-op (series_slug column no longer exists)
      assert :ok = SeedFromFiles.finalize_read_chapters()
    end
  end

  defp get_column_names(table) do
    result = Ecto.Adapters.SQL.query!(Repo, "PRAGMA table_info(#{table})", [])
    Enum.map(result.rows, fn row -> Enum.at(row, 1) end)
  end
end

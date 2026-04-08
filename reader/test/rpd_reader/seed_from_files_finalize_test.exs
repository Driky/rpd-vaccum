defmodule RpdReader.SeedFromFiles.FinalizeTest do
  use RpdReader.DataCase

  alias RpdReader.SeedFromFiles

  # finalize_read_chapters/0 is a no-op as of the volumed-chapter-routing
  # migration (20260408212313), which removed the legacy series_slug /
  # chapter_number columns from read_chapters and migrated read tracking to
  # chapter_id FK.  The function is kept for backward compatibility (safe to
  # call on any deploy regardless of which migrations have already run).

  describe "finalize_read_chapters/0" do
    test "returns :ok when called on a fully migrated database" do
      assert :ok = SeedFromFiles.finalize_read_chapters()
    end

    test "is idempotent — calling twice returns :ok both times" do
      assert :ok = SeedFromFiles.finalize_read_chapters()
      assert :ok = SeedFromFiles.finalize_read_chapters()
    end
  end
end

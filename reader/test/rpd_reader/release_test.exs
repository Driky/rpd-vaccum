defmodule RpdReader.ReleaseTest do
  use RpdReader.DataCase

  alias RpdReader.Catalog.{Chapter, Series}
  alias RpdReader.Release
  alias RpdReader.Repo

  describe "migrate_and_seed/0" do
    test "seeds series and chapters without crashing" do
      assert :ok = Release.migrate_and_seed()

      assert Repo.aggregate(Series, :count) > 0
      assert Repo.aggregate(Chapter, :count) > 0
    end

    test "is idempotent — can be called twice without error" do
      assert :ok = Release.migrate_and_seed()
      assert :ok = Release.migrate_and_seed()
    end
  end
end

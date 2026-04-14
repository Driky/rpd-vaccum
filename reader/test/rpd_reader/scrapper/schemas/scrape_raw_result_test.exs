defmodule RpdReader.Scrapper.Schemas.ScrapeRawResultTest do
  use RpdReader.DataCase, async: false

  import RpdReader.CatalogFixtures

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.ScrapeRawResult

  describe "changeset/2 with binary raw_data" do
    test "changeset is valid with PNG binary data" do
      series = series_fixture()
      png_magic = <<0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A>>

      changeset =
        ScrapeRawResult.changeset(%ScrapeRawResult{}, %{
          artifact_type: "cover",
          series_id: series.id,
          adapter_module: "Elixir.RpdReader.Scrapper.TestAdapter",
          url: "https://example.com/cover.png",
          raw_data: png_magic,
          fetched_at: DateTime.utc_now()
        })

      assert changeset.valid?
    end

    test "Repo.insert succeeds with PNG binary data (requires BYTEA column)" do
      series = series_fixture()
      png_magic = <<0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A>>

      result =
        %ScrapeRawResult{}
        |> ScrapeRawResult.changeset(%{
          artifact_type: "cover",
          series_id: series.id,
          adapter_module: "Elixir.RpdReader.Scrapper.TestAdapter",
          url: "https://example.com/cover.png",
          raw_data: png_magic,
          fetched_at: DateTime.utc_now()
        })
        |> Repo.insert()

      assert {:ok, row} = result
      assert row.raw_data == png_magic
    end
  end
end

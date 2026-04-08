defmodule RpdReader.Catalog.VolumeTest do
  use RpdReader.DataCase

  alias RpdReader.Catalog.Series
  alias RpdReader.Catalog.Volume
  alias RpdReader.Repo

  defp series_fixture do
    Repo.insert!(
      Series.changeset(%Series{}, %{slug: "test-series", title: "Test", format: "volumed"})
    )
  end

  describe "changeset/2" do
    test "valid attrs produce a valid changeset" do
      series = series_fixture()
      changeset = Volume.changeset(%Volume{}, %{number: 1, series_id: series.id})
      assert changeset.valid?
    end

    test "number is required" do
      series = series_fixture()
      changeset = Volume.changeset(%Volume{}, %{series_id: series.id})
      assert %{number: ["can't be blank"]} = errors_on(changeset)
    end

    test "series_id is required" do
      changeset = Volume.changeset(%Volume{}, %{number: 1})
      assert %{series_id: ["can't be blank"]} = errors_on(changeset)
    end

    test "uniqueness of (series_id, number) enforced at DB level" do
      series = series_fixture()
      attrs = %{number: 1, series_id: series.id}

      Repo.insert!(Volume.changeset(%Volume{}, attrs))

      {:error, changeset} = Repo.insert(Volume.changeset(%Volume{}, attrs))
      assert %{number: ["has already been taken"]} = errors_on(changeset)
    end

    test "title is optional" do
      series = series_fixture()
      changeset = Volume.changeset(%Volume{}, %{number: 1, series_id: series.id, title: "Vol 1"})
      assert changeset.valid?
    end

    test "different volumes in the same series are allowed" do
      series = series_fixture()
      Repo.insert!(Volume.changeset(%Volume{}, %{number: 1, series_id: series.id}))
      {:ok, _} = Repo.insert(Volume.changeset(%Volume{}, %{number: 2, series_id: series.id}))
    end
  end
end

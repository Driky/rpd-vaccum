defmodule RpdReader.Catalog.SeriesTest do
  use RpdReader.DataCase

  alias RpdReader.Catalog.Series
  alias RpdReader.Repo

  describe "changeset/2" do
    test "valid attrs produce a valid changeset" do
      attrs = %{slug: "my-series", title: "My Series", format: "flat"}
      changeset = Series.changeset(%Series{}, attrs)
      assert changeset.valid?
    end

    test "slug is required" do
      changeset = Series.changeset(%Series{}, %{title: "Title", format: "flat"})
      assert %{slug: ["can't be blank"]} = errors_on(changeset)
    end

    test "title is required" do
      changeset = Series.changeset(%Series{}, %{slug: "slug", format: "flat"})
      assert %{title: ["can't be blank"]} = errors_on(changeset)
    end

    test "format is required" do
      changeset = Series.changeset(%Series{}, %{slug: "slug", title: "Title"})
      assert %{format: ["can't be blank"]} = errors_on(changeset)
    end

    test "format must be flat or volumed" do
      changeset = Series.changeset(%Series{}, %{slug: "slug", title: "Title", format: "other"})
      assert %{format: [_ | _]} = errors_on(changeset)
    end

    test "format flat is valid" do
      changeset = Series.changeset(%Series{}, %{slug: "slug", title: "Title", format: "flat"})
      assert changeset.valid?
    end

    test "format volumed is valid" do
      changeset =
        Series.changeset(%Series{}, %{slug: "slug", title: "Title", format: "volumed"})

      assert changeset.valid?
    end

    test "slug uniqueness is enforced at the DB level" do
      attrs = %{slug: "duplicate-slug", title: "Title", format: "flat"}

      Repo.insert!(Series.changeset(%Series{}, attrs))

      {:error, changeset} = Repo.insert(Series.changeset(%Series{}, attrs))
      assert %{slug: ["has already been taken"]} = errors_on(changeset)
    end

    test "source defaults to scraped" do
      changeset = Series.changeset(%Series{}, %{slug: "slug", title: "Title", format: "flat"})
      assert Ecto.Changeset.get_field(changeset, :source) == "scraped"
    end
  end
end

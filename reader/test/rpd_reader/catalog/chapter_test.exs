defmodule RpdReader.Catalog.ChapterTest do
  use RpdReader.DataCase

  alias RpdReader.Catalog.{Chapter, Series}
  alias RpdReader.Repo

  defp series_fixture do
    Repo.insert!(
      Series.changeset(%Series{}, %{slug: "test-series", title: "Test", format: "flat"})
    )
  end

  defp valid_attrs(series) do
    %{
      global_number: 1,
      title: "Chapter 1",
      content: "# Chapter 1\n\nHello world.",
      content_html: "<h1>Chapter 1</h1>\n<p>Hello world.</p>",
      series_id: series.id
    }
  end

  describe "changeset/2" do
    test "valid attrs produce a valid changeset" do
      series = series_fixture()
      changeset = Chapter.changeset(%Chapter{}, valid_attrs(series))
      assert changeset.valid?
    end

    test "global_number is required" do
      series = series_fixture()
      attrs = valid_attrs(series) |> Map.delete(:global_number)
      changeset = Chapter.changeset(%Chapter{}, attrs)
      assert %{global_number: ["can't be blank"]} = errors_on(changeset)
    end

    test "title is required" do
      series = series_fixture()
      attrs = valid_attrs(series) |> Map.delete(:title)
      changeset = Chapter.changeset(%Chapter{}, attrs)
      assert %{title: ["can't be blank"]} = errors_on(changeset)
    end

    test "content is required" do
      series = series_fixture()
      attrs = valid_attrs(series) |> Map.delete(:content)
      changeset = Chapter.changeset(%Chapter{}, attrs)
      assert %{content: ["can't be blank"]} = errors_on(changeset)
    end

    test "series_id is required" do
      series = series_fixture()
      attrs = valid_attrs(series) |> Map.delete(:series_id)
      changeset = Chapter.changeset(%Chapter{}, attrs)
      assert %{series_id: ["can't be blank"]} = errors_on(changeset)
    end

    test "source must be scraped, pdf, or manual" do
      series = series_fixture()
      attrs = valid_attrs(series) |> Map.put(:source, "other")
      changeset = Chapter.changeset(%Chapter{}, attrs)
      assert %{source: [_ | _]} = errors_on(changeset)
    end

    test "source scraped is valid" do
      series = series_fixture()

      changeset =
        Chapter.changeset(%Chapter{}, valid_attrs(series) |> Map.put(:source, "scraped"))

      assert changeset.valid?
    end

    test "source pdf is valid" do
      series = series_fixture()
      changeset = Chapter.changeset(%Chapter{}, valid_attrs(series) |> Map.put(:source, "pdf"))
      assert changeset.valid?
    end

    test "source manual is valid" do
      series = series_fixture()
      changeset = Chapter.changeset(%Chapter{}, valid_attrs(series) |> Map.put(:source, "manual"))
      assert changeset.valid?
    end

    test "global_number unique within series enforced at DB level" do
      series = series_fixture()
      Repo.insert!(Chapter.changeset(%Chapter{}, valid_attrs(series)))
      {:error, changeset} = Repo.insert(Chapter.changeset(%Chapter{}, valid_attrs(series)))
      assert %{series_id: ["has already been taken"]} = errors_on(changeset)
    end

    test "same global_number in different series is allowed" do
      series1 =
        Repo.insert!(Series.changeset(%Series{}, %{slug: "s1", title: "S1", format: "flat"}))

      series2 =
        Repo.insert!(Series.changeset(%Series{}, %{slug: "s2", title: "S2", format: "flat"}))

      Repo.insert!(Chapter.changeset(%Chapter{}, valid_attrs(series1)))
      {:ok, _} = Repo.insert(Chapter.changeset(%Chapter{}, valid_attrs(series2)))
    end
  end
end

defmodule RpdReaderWeb.SeriesManagementLiveTest do
  use RpdReaderWeb.ConnCase

  import Phoenix.LiveViewTest
  import RpdReader.AccountsFixtures

  alias RpdReader.Catalog
  alias RpdReader.Catalog.Series
  alias RpdReader.Repo

  defp series_fixture(attrs \\ %{}) do
    defaults = %{
      slug: "test-series-#{System.unique_integer([:positive])}",
      title: "Test Series",
      format: "flat"
    }

    Repo.insert!(Series.changeset(%Series{}, Map.merge(defaults, attrs)))
  end

  describe "access control" do
    test "admin user can access /series-management", %{conn: conn} do
      admin = admin_user_fixture()
      conn = log_in_user(conn, admin)

      {:ok, lv, html} = live(conn, ~p"/series-management")
      assert html =~ "Series Management"
      # Stop the LiveView so it releases its DB connection before the next test
      :ok = GenServer.stop(lv.pid, :normal, 1_000)
    end

    test "non-admin authenticated user is redirected from /series-management", %{conn: conn} do
      user = user_fixture()
      conn = log_in_user(conn, user)

      assert {:error, {:redirect, %{to: "/"}}} = live(conn, ~p"/series-management")
    end
  end

  describe "Add Series" do
    setup %{conn: conn} do
      admin = admin_user_fixture()
      conn = log_in_user(conn, admin)
      %{conn: conn}
    end

    test "valid submission creates series and shows it in list", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv |> element("#open-add-series") |> render_click()

      assert has_element?(lv, "#add-series-form")

      lv
      |> form("#add-series-form",
        series: %{slug: "my-new-series", title: "My New Series", format: "flat"}
      )
      |> render_submit()

      assert has_element?(lv, "[data-series-slug='my-new-series']")
    end

    test "duplicate slug shows inline error", %{conn: conn} do
      series_fixture(%{slug: "existing-series", title: "Existing", format: "flat"})
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv |> element("#open-add-series") |> render_click()

      result =
        lv
        |> form("#add-series-form",
          series: %{slug: "existing-series", title: "Another", format: "flat"}
        )
        |> render_submit()

      assert result =~ "has already been taken"
      assert has_element?(lv, "#add-series-form")
    end

    test "empty slug shows validation error", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv |> element("#open-add-series") |> render_click()

      result =
        lv
        |> form("#add-series-form", series: %{slug: "", title: "Some Title", format: "flat"})
        |> render_submit()

      assert result =~ "can&#39;t be blank"
      assert has_element?(lv, "#add-series-form")
    end
  end

  describe "Add Volume" do
    setup %{conn: conn} do
      admin = admin_user_fixture()
      conn = log_in_user(conn, admin)
      %{conn: conn}
    end

    test "creates volume for volumed series", %{conn: conn} do
      series = series_fixture(%{slug: "volumed-series", title: "Volumed", format: "volumed"})
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv |> element("#open-add-volume-#{series.id}") |> render_click()

      assert has_element?(lv, "#add-volume-form")

      lv
      |> form("#add-volume-form", volume: %{number: "1", title: "Volume 1"})
      |> render_submit()

      refute has_element?(lv, "#add-volume-form")
    end

    test "rejects duplicate volume number", %{conn: conn} do
      series = series_fixture(%{slug: "vol-dup-series", title: "Vol Dup", format: "volumed"})
      Catalog.create_volume(series, %{number: 1})
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      lv |> element("#open-add-volume-#{series.id}") |> render_click()

      result =
        lv
        |> form("#add-volume-form", volume: %{number: "1"})
        |> render_submit()

      assert result =~ "has already been taken"
      assert has_element?(lv, "#add-volume-form")
    end

    test "add volume action is absent for flat series", %{conn: conn} do
      series = series_fixture(%{slug: "flat-series", title: "Flat", format: "flat"})
      {:ok, lv, _html} = live(conn, ~p"/series-management")

      refute has_element?(lv, "#open-add-volume-#{series.id}")
    end
  end
end

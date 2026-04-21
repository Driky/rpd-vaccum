defmodule RpdReader.Scrapper.Workers.StoreSeriesMetaTest do
  use RpdReader.DataCase, async: false
  use Oban.Testing, repo: RpdReader.Repo

  import Ecto.Query
  import RpdReader.CatalogFixtures

  alias RpdReader.Catalog.{Genre, Series}
  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.{ScrapeJobLog, ScrapeParsedResult, ScrapeRawResult}
  alias RpdReader.Scrapper.Workers.StoreSeriesMeta

  @test_adapter "Elixir.RpdReader.Scrapper.TestAdapter"

  defp insert_pipeline_rows(series, parsed_data) do
    {:ok, raw} =
      %ScrapeRawResult{}
      |> ScrapeRawResult.changeset(%{
        oban_job_id: System.unique_integer([:positive]),
        artifact_type: "series_meta",
        series_id: series.id,
        adapter_module: @test_adapter,
        url: "https://example.com/series",
        raw_data: "<html/>",
        fetched_at: DateTime.utc_now()
      })
      |> Repo.insert()

    {:ok, parsed} =
      %ScrapeParsedResult{}
      |> ScrapeParsedResult.changeset(%{
        oban_job_id: System.unique_integer([:positive]),
        raw_result_id: raw.id,
        parsed_data: parsed_data,
        parsed_at: DateTime.utc_now()
      })
      |> Repo.insert()

    parsed
  end

  describe "perform/1" do
    test "calls Catalog.upsert_series with title and synopsis from parsed data", %{} do
      series = series_fixture(%{slug: "store-series-meta-upsert"})

      parsed_data = %{
        "title" => "Updated Title",
        "synopsis" => "Updated synopsis",
        "genres" => []
      }

      parsed = insert_pipeline_rows(series, parsed_data)

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{"series_id" => series.id, "parsed_result_id" => parsed.id}
      }

      :ok = StoreSeriesMeta.perform(job)

      updated = Repo.get!(Series, series.id)
      assert updated.title == "Updated Title"
      assert updated.synopsis == "Updated synopsis"
    end

    test "upserts genres present in parsed data", %{} do
      series = series_fixture(%{slug: "store-series-meta-genres-upsert"})

      parsed_data = %{
        "title" => "Series With Genres",
        "synopsis" => "Synopsis",
        "genres" => ["Action", "Fantasy"]
      }

      parsed = insert_pipeline_rows(series, parsed_data)

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{"series_id" => series.id, "parsed_result_id" => parsed.id}
      }

      :ok = StoreSeriesMeta.perform(job)

      genre_names =
        Repo.all(
          from(g in Genre,
            join: sg in "series_genres",
            on: sg.genre_id == g.id,
            where: sg.series_id == ^series.id,
            select: g.name
          )
        )

      assert Enum.sort(genre_names) == ["Action", "Fantasy"]
    end

    test "adds new genres and removes stale ones on second call", %{} do
      series = series_fixture(%{slug: "store-series-meta-reconcile"})

      parsed_data1 = %{
        "title" => "T",
        "synopsis" => "S",
        "genres" => ["Action", "Drama"]
      }

      parsed1 = insert_pipeline_rows(series, parsed_data1)

      :ok =
        StoreSeriesMeta.perform(%Oban.Job{
          id: System.unique_integer([:positive]),
          args: %{"series_id" => series.id, "parsed_result_id" => parsed1.id}
        })

      # Second call: "Drama" removed, "Fantasy" added
      parsed_data2 = %{"title" => "T", "synopsis" => "S", "genres" => ["Action", "Fantasy"]}
      parsed2 = insert_pipeline_rows(series, parsed_data2)

      :ok =
        StoreSeriesMeta.perform(%Oban.Job{
          id: System.unique_integer([:positive]),
          args: %{"series_id" => series.id, "parsed_result_id" => parsed2.id}
        })

      genre_names =
        Repo.all(
          from(g in Genre,
            join: sg in "series_genres",
            on: sg.genre_id == g.id,
            where: sg.series_id == ^series.id,
            select: g.name
          )
        )

      assert Enum.sort(genre_names) == ["Action", "Fantasy"]
    end

    test "does not crash when parsed title is nil and retains pre-existing title", %{} do
      series = series_fixture(%{slug: "store-series-meta-nil-title", title: "Original Title"})

      parsed_data = %{"title" => nil, "synopsis" => nil, "genres" => []}
      parsed = insert_pipeline_rows(series, parsed_data)

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{"series_id" => series.id, "parsed_result_id" => parsed.id}
      }

      assert :ok = StoreSeriesMeta.perform(job)

      updated = Repo.get!(Series, series.id)
      assert updated.title == "Original Title"
    end

    test "does not crash when parsed title is blank and retains pre-existing title", %{} do
      series = series_fixture(%{slug: "store-series-meta-blank-title", title: "Existing Title"})

      parsed_data = %{"title" => "", "synopsis" => "", "genres" => []}
      parsed = insert_pipeline_rows(series, parsed_data)

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{"series_id" => series.id, "parsed_result_id" => parsed.id}
      }

      assert :ok = StoreSeriesMeta.perform(job)

      updated = Repo.get!(Series, series.id)
      assert updated.title == "Existing Title"
    end

    test "enqueues FetchCover with cover_url when parsed data contains cover_url", %{} do
      series = series_fixture(%{slug: "store-series-meta-cover-url"})

      parsed_data = %{
        "title" => "Covered Series",
        "synopsis" => "Synopsis",
        "cover_url" => "https://cdn.example.com/covers/cover.png",
        "genres" => []
      }

      parsed = insert_pipeline_rows(series, parsed_data)

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_id" => series.id,
          "parsed_result_id" => parsed.id,
          "coordinator_job_id" => System.unique_integer([:positive])
        }
      }

      :ok = StoreSeriesMeta.perform(job)

      assert_enqueued(
        worker: RpdReader.Scrapper.Workers.FetchCover,
        args: %{
          "series_id" => series.id,
          "cover_url" => "https://cdn.example.com/covers/cover.png"
        }
      )
    end

    test "enqueues FetchCover and records lineage when cover_url present", %{} do
      series = series_fixture(%{slug: "store-series-meta-cover-lineage"})

      parsed_data = %{
        "title" => "Lineage Series",
        "synopsis" => "Synopsis",
        "cover_url" => "https://cdn.example.com/covers/lineage.png",
        "genres" => []
      }

      parsed = insert_pipeline_rows(series, parsed_data)

      job_id = System.unique_integer([:positive])

      job = %Oban.Job{
        id: job_id,
        args: %{
          "series_id" => series.id,
          "parsed_result_id" => parsed.id,
          "coordinator_job_id" => System.unique_integer([:positive])
        }
      }

      :ok = StoreSeriesMeta.perform(job)

      lineage_count =
        Repo.one(
          from(l in "scrape_job_lineage",
            where: l.parent_job_id == ^job_id,
            select: count()
          )
        )

      assert lineage_count == 1
    end

    test "does NOT enqueue FetchCover when parsed data has no cover_url", %{} do
      series = series_fixture(%{slug: "store-series-meta-no-cover"})

      parsed_data = %{
        "title" => "No Cover Series",
        "synopsis" => "Synopsis",
        "genres" => []
      }

      parsed = insert_pipeline_rows(series, parsed_data)

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        args: %{
          "series_id" => series.id,
          "parsed_result_id" => parsed.id,
          "coordinator_job_id" => System.unique_integer([:positive])
        }
      }

      :ok = StoreSeriesMeta.perform(job)

      refute_enqueued(worker: RpdReader.Scrapper.Workers.FetchCover)
    end

    test "does not delete genre rows used by other series", %{} do
      series1 = series_fixture(%{slug: "store-series-meta-shared-genre-1"})
      series2 = series_fixture(%{slug: "store-series-meta-shared-genre-2"})

      # Both series have "Action" genre
      parsed_data1 = %{"title" => "S1", "synopsis" => "", "genres" => ["Action"]}
      parsed1 = insert_pipeline_rows(series1, parsed_data1)

      :ok =
        StoreSeriesMeta.perform(%Oban.Job{
          id: System.unique_integer([:positive]),
          args: %{"series_id" => series1.id, "parsed_result_id" => parsed1.id}
        })

      parsed_data2 = %{"title" => "S2", "synopsis" => "", "genres" => ["Action"]}
      parsed2 = insert_pipeline_rows(series2, parsed_data2)

      :ok =
        StoreSeriesMeta.perform(%Oban.Job{
          id: System.unique_integer([:positive]),
          args: %{"series_id" => series2.id, "parsed_result_id" => parsed2.id}
        })

      # Now series1 loses "Action"
      parsed_data3 = %{"title" => "S1", "synopsis" => "", "genres" => []}
      parsed3 = insert_pipeline_rows(series1, parsed_data3)

      :ok =
        StoreSeriesMeta.perform(%Oban.Job{
          id: System.unique_integer([:positive]),
          args: %{"series_id" => series1.id, "parsed_result_id" => parsed3.id}
        })

      # The Genre row for "Action" must still exist (used by series2)
      assert Repo.get_by(Genre, name: "Action") != nil

      # series2 still has "Action"
      genre_names_2 =
        Repo.all(
          from(g in Genre,
            join: sg in "series_genres",
            on: sg.genre_id == g.id,
            where: sg.series_id == ^series2.id,
            select: g.name
          )
        )

      assert genre_names_2 == ["Action"]
    end

    test "logs stored message at success level" do
      series = series_fixture(%{slug: "store-series-meta-log"})
      parsed = insert_pipeline_rows(series, %{"title" => "Log Test Series"})

      job_id = System.unique_integer([:positive])

      job = %Oban.Job{
        id: job_id,
        args: %{"series_id" => series.id, "parsed_result_id" => parsed.id}
      }

      :ok = StoreSeriesMeta.perform(job)

      log =
        Repo.one!(
          from(l in ScrapeJobLog,
            where: l.oban_job_id == ^job_id and l.level == "success"
          )
        )

      assert log.message == "[Series meta] Stored to catalog"
    end

    test "broadcasts :completed to coordinator topic on success (15.6)" do
      series = series_fixture(%{slug: "store-series-meta-broadcast"})
      parsed = insert_pipeline_rows(series, %{"title" => "Broadcast Test"})

      coordinator_id = System.unique_integer([:positive])
      job_id = System.unique_integer([:positive])
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{coordinator_id}")

      job = %Oban.Job{
        id: job_id,
        args: %{
          "series_id" => series.id,
          "parsed_result_id" => parsed.id,
          "coordinator_job_id" => coordinator_id
        }
      }

      :ok = StoreSeriesMeta.perform(job)

      assert_receive {:job_state, ^coordinator_id, :completed}
    end
  end
end

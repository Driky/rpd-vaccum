defmodule RpdReader.Scrapper.Adapters.RapidTest do
  use ExUnit.Case, async: false

  alias RpdReader.Scrapper.Adapters.Rapid

  @fixtures_dir Path.expand("../../../support/fixtures/scrapper", __DIR__)

  defp fixture(name), do: File.read!(Path.join(@fixtures_dir, name))

  # ── fetch_series_meta/1 (task 3.1) ─────────────────────────────────────────

  describe "fetch_series_meta/1" do
    setup do
      System.put_env("FLARESOLVERR_URL", "http://localhost")
      on_exit(fn -> System.delete_env("FLARESOLVERR_URL") end)
      :ok
    end

    # Helper: build FlareSolverr-wrapped response for series API responses
    defp series_meta_solver_response(json_data) do
      Jason.encode!(%{"solution" => %{"response" => Jason.encode!(json_data)}})
    end

    test "requests the series API URL through FlareSolverr" do
      test_pid = self()

      plug = fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        send(test_pid, {:payload, Jason.decode!(body)})

        response = series_meta_solver_response([%{"id" => "uuid", "name" => "T"}])
        Plug.Conn.send_resp(conn, 200, response)
      end

      assert {:ok, _body} =
               Rapid.fetch_series_meta("https://example.com/series/my-series",
                 req_options: [plug: plug]
               )

      assert_received {:payload, payload}
      assert payload["url"] =~ "/api/db/rest/v1/series"
      assert payload["url"] =~ "slug=eq.my-series"
      assert payload["url"] =~ "select=*"
    end

    test "extracts slug from last URL path segment" do
      test_pid = self()

      plug = fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        send(test_pid, {:payload, Jason.decode!(body)})

        response = series_meta_solver_response([%{"id" => "u", "name" => "T"}])
        Plug.Conn.send_resp(conn, 200, response)
      end

      Rapid.fetch_series_meta(
        "https://example.com/series/multi-word-slug-here",
        req_options: [plug: plug]
      )

      assert_received {:payload, payload}
      assert payload["url"] =~ "slug=eq.multi-word-slug-here"
    end

    test "sends apikey in FlareSolverr payload headers on every request" do
      test_pid = self()

      plug = fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        send(test_pid, {:payload, Jason.decode!(body)})

        response = series_meta_solver_response([%{"id" => "u", "name" => "T"}])
        Plug.Conn.send_resp(conn, 200, response)
      end

      Rapid.fetch_series_meta("https://example.com/series/s", req_options: [plug: plug])

      assert_received {:payload, payload}
      assert payload["headers"]["apikey"] == "anon_placeholder"
    end

    test "returns {:ok, json_body} on 200" do
      plug = fn conn ->
        response = series_meta_solver_response([%{"id" => "uuid", "name" => "T"}])
        Plug.Conn.send_resp(conn, 200, response)
      end

      assert {:ok, body} =
               Rapid.fetch_series_meta("https://example.com/series/s", req_options: [plug: plug])

      assert is_binary(body)
      decoded = Jason.decode!(body)
      assert decoded["base_url"] == "https://example.com"
    end
  end

  # ── parse_series_meta/1 (task 3.3) ─────────────────────────────────────────

  describe "parse_series_meta/1" do
    defp series_meta_input(overrides \\ %{}) do
      base = %{
        "base_url" => "https://cdn.example.com",
        "series_url" => "https://cdn.example.com/series/my-series",
        "data" => [
          %{
            "id" => "efd370ed-1234-5678-9abc-def012345678",
            "name" => "The Beginning After The End",
            "synopsis" => "King Grey has unrivaled strength",
            "cover_url" => "/assets/public/covers/tbate/cover.png"
          }
        ]
      }

      Jason.encode!(Map.merge(base, overrides))
    end

    test "extracts title from name field" do
      assert {:ok, meta} = Rapid.parse_series_meta(series_meta_input())
      assert meta.title == "The Beginning After The End"
    end

    test "extracts synopsis" do
      assert {:ok, meta} = Rapid.parse_series_meta(series_meta_input())
      assert meta.synopsis =~ "King Grey has unrivaled strength"
    end

    test "constructs absolute cover_url from base URL + relative path" do
      assert {:ok, meta} = Rapid.parse_series_meta(series_meta_input())
      assert meta.cover_url == "https://cdn.example.com/assets/public/covers/tbate/cover.png"
    end

    test "extracts series_uuid from id field" do
      assert {:ok, meta} = Rapid.parse_series_meta(series_meta_input())
      assert meta.series_uuid == "efd370ed-1234-5678-9abc-def012345678"
    end

    test "returns nil cover_url when cover_url field is absent" do
      input =
        Jason.encode!(%{
          "base_url" => "https://cdn.example.com",
          "series_url" => "https://cdn.example.com/series/my-series",
          "data" => [%{"id" => "uuid", "name" => "No Cover", "synopsis" => "S"}]
        })

      assert {:ok, meta} = Rapid.parse_series_meta(input)
      assert is_nil(meta.cover_url)
    end

    test "returns {:error, :series_not_found} when data array is empty" do
      input =
        Jason.encode!(%{
          "base_url" => "https://cdn.example.com",
          "series_url" => "https://cdn.example.com/series/missing",
          "data" => []
        })

      assert {:error, :series_not_found} = Rapid.parse_series_meta(input)
    end
  end

  # ── fetch_series_meta/1 — FlareSolverr backend (task 6.3) ──────────────────

  describe "fetch_series_meta/1 via FlareSolverr" do
    setup do
      System.put_env("FLARESOLVERR_URL", "http://localhost")
      on_exit(fn -> System.delete_env("FLARESOLVERR_URL") end)
      :ok
    end

    test "posts to FlareSolverr (not a direct GET)" do
      test_pid = self()

      plug = fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        send(test_pid, {:method, conn.method, Jason.decode!(body)})

        series_json = Jason.encode!([%{"id" => "uuid", "name" => "T"}])
        response = Jason.encode!(%{"solution" => %{"response" => series_json}})
        Plug.Conn.send_resp(conn, 200, response)
      end

      assert {:ok, _} =
               Rapid.fetch_series_meta("https://example.com/series/my-series",
                 req_options: [plug: plug]
               )

      assert_received {:method, "POST", _payload}
    end

    test "includes apikey in FlareSolverr payload headers" do
      test_pid = self()

      plug = fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        send(test_pid, {:payload, Jason.decode!(body)})

        series_json = Jason.encode!([%{"id" => "uuid", "name" => "T"}])
        response = Jason.encode!(%{"solution" => %{"response" => series_json}})
        Plug.Conn.send_resp(conn, 200, response)
      end

      Rapid.fetch_series_meta("https://example.com/series/my-series",
        req_options: [plug: plug]
      )

      assert_received {:payload, payload}
      assert payload["headers"] == %{"apikey" => "anon_placeholder"}
    end
  end

  # ── fetch_chapter_list/1 — FlareSolverr backend (task 6.3) ─────────────────

  describe "fetch_chapter_list/1 via FlareSolverr" do
    setup do
      System.put_env("FLARESOLVERR_URL", "http://localhost")
      on_exit(fn -> System.delete_env("FLARESOLVERR_URL") end)
      :ok
    end

    defp flaresolverr_response(json_data) do
      Jason.encode!(%{"solution" => %{"response" => Jason.encode!(json_data)}})
    end

    test "posts to FlareSolverr (not a direct GET)" do
      test_pid = self()
      call_count = :counters.new(1, [:atomics])

      plug = fn conn ->
        :counters.add(call_count, 1, 1)
        n = :counters.get(call_count, 1)
        send(test_pid, {:method, n, conn.method})

        response =
          if n == 1,
            do: flaresolverr_response([%{"id" => "uuid"}]),
            else: flaresolverr_response([])

        Plug.Conn.send_resp(conn, 200, response)
      end

      Rapid.fetch_chapter_list("https://example.com/series/my-series",
        req_options: [plug: plug]
      )

      assert_received {:method, 1, "POST"}
    end

    test "includes apikey in FlareSolverr payload headers for both calls" do
      test_pid = self()
      call_count = :counters.new(1, [:atomics])

      plug = fn conn ->
        :counters.add(call_count, 1, 1)
        n = :counters.get(call_count, 1)

        {:ok, body, conn} = Plug.Conn.read_body(conn)
        send(test_pid, {:payload, n, Jason.decode!(body)})

        response =
          if n == 1,
            do: flaresolverr_response([%{"id" => "uuid"}]),
            else: flaresolverr_response([])

        Plug.Conn.send_resp(conn, 200, response)
      end

      Rapid.fetch_chapter_list("https://example.com/series/my-series",
        req_options: [plug: plug]
      )

      assert_received {:payload, 1, payload1}
      assert_received {:payload, 2, payload2}
      assert payload1["headers"] == %{"apikey" => "anon_placeholder"}
      assert payload2["headers"] == %{"apikey" => "anon_placeholder"}
    end
  end

  # ── fetch_chapter_list/1 (task 4.1) ────────────────────────────────────────

  describe "fetch_chapter_list/1" do
    setup do
      System.put_env("FLARESOLVERR_URL", "http://localhost")
      on_exit(fn -> System.delete_env("FLARESOLVERR_URL") end)
      :ok
    end

    # Helper: build a FlareSolverr response wrapping the given JSON data
    defp chapter_list_solver_response(json_data) do
      Jason.encode!(%{"solution" => %{"response" => Jason.encode!(json_data)}})
    end

    # Plug that reads the FlareSolverr POST body and routes by call index
    defp chapter_list_test_plug(test_pid, call_count, responses) do
      fn conn ->
        :counters.add(call_count, 1, 1)
        n = :counters.get(call_count, 1)

        {:ok, body, conn} = Plug.Conn.read_body(conn)
        send(test_pid, {:call, n, Jason.decode!(body)})

        response = Enum.at(responses, n - 1, chapter_list_solver_response([]))
        Plug.Conn.send_resp(conn, 200, response)
      end
    end

    test "resolves UUID via /api/db/rest/v1/series?slug=eq.{slug}&select=id first" do
      test_pid = self()
      call_count = :counters.new(1, [:atomics])

      responses = [
        chapter_list_solver_response([%{"id" => "test-uuid-1234"}]),
        chapter_list_solver_response([])
      ]

      plug = chapter_list_test_plug(test_pid, call_count, responses)
      Rapid.fetch_chapter_list("https://example.com/series/my-series", req_options: [plug: plug])

      assert_received {:call, 1, payload1}
      assert payload1["url"] =~ "/api/db/rest/v1/series"
      assert payload1["url"] =~ "slug=eq.my-series"
      assert payload1["url"] =~ "select=id"
    end

    test "fetches chapters with series UUID from second call" do
      test_pid = self()
      call_count = :counters.new(1, [:atomics])

      responses = [
        chapter_list_solver_response([%{"id" => "abc-uuid-456"}]),
        chapter_list_solver_response([])
      ]

      plug = chapter_list_test_plug(test_pid, call_count, responses)
      Rapid.fetch_chapter_list("https://example.com/series/my-series", req_options: [plug: plug])

      assert_received {:call, 2, payload2}
      assert payload2["url"] =~ "/api/db/rest/v1/chapters"
      assert payload2["url"] =~ "series_id=eq.abc-uuid-456"
      assert payload2["url"] =~ "order=chapter_number.asc"
    end

    test "second call select parameter does not contain content" do
      test_pid = self()
      call_count = :counters.new(1, [:atomics])

      responses = [
        chapter_list_solver_response([%{"id" => "test-uuid-5678"}]),
        chapter_list_solver_response([])
      ]

      plug = chapter_list_test_plug(test_pid, call_count, responses)
      Rapid.fetch_chapter_list("https://example.com/series/my-series", req_options: [plug: plug])

      assert_received {:call, 2, payload2}
      assert payload2["url"] =~ "select="
      refute payload2["url"] =~ "content"
    end

    test "returns {:ok, wrapped_json} on success" do
      call_count = :counters.new(1, [:atomics])

      responses = [
        chapter_list_solver_response([%{"id" => "uuid-xyz"}]),
        chapter_list_solver_response([
          %{"chapter_number" => 1, "title" => "Ch 1", "slug" => "ch-1"}
        ])
      ]

      plug =
        chapter_list_test_plug(self(), call_count, responses)

      assert {:ok, body} =
               Rapid.fetch_chapter_list("https://example.com/series/s",
                 req_options: [plug: plug]
               )

      decoded = Jason.decode!(body)
      assert decoded["base_url"] == "https://example.com"
      assert decoded["series_url"] == "https://example.com/series/s"
      assert is_list(decoded["chapters"])
    end
  end

  # ── parse_chapter_list/1 (task 4.3) ────────────────────────────────────────

  describe "parse_chapter_list/1" do
    @base_url "https://example.com"
    @series_url "https://example.com/series/my-series"

    # A past time that is definitely <= now
    @past "2020-01-01T00:00:00Z"
    # A far-future time that is definitely > now
    @future "2099-01-01T00:00:00Z"

    defp chapter_list_input(chapters) do
      Jason.encode!(%{
        "base_url" => @base_url,
        "series_url" => @series_url,
        "chapters" => chapters
      })
    end

    defp make_chapter(overrides \\ %{}) do
      Map.merge(
        %{
          "chapter_number" => 1,
          "title" => "Chapter 1",
          "slug" => "ch-1-slug",
          "content" => "Chapter one content.",
          "free_at" => @past,
          "access_type" => "FREE"
        },
        overrides
      )
    end

    test "includes chapters where free_at <= now" do
      input = chapter_list_input([make_chapter(%{"free_at" => @past})])
      assert {:ok, chapters} = Rapid.parse_chapter_list(input)
      assert length(chapters) == 1
    end

    test "excludes chapters where free_at > now" do
      input = chapter_list_input([make_chapter(%{"free_at" => @future})])
      assert {:ok, chapters} = Rapid.parse_chapter_list(input)
      assert chapters == []
    end

    test "includes PREMIUM chapters when free_at <= now" do
      input =
        chapter_list_input([
          make_chapter(%{"access_type" => "PREMIUM", "free_at" => @past})
        ])

      assert {:ok, chapters} = Rapid.parse_chapter_list(input)
      assert length(chapters) == 1
    end

    test "excludes chapters with nil free_at" do
      input = chapter_list_input([make_chapter(%{"free_at" => nil})])
      assert {:ok, chapters} = Rapid.parse_chapter_list(input)
      assert chapters == []
    end

    test "constructs chapter URL as {base_url}/series/{series_slug}/{chapter_slug}" do
      input = chapter_list_input([make_chapter(%{"slug" => "givs1y5"})])
      assert {:ok, [ch]} = Rapid.parse_chapter_list(input)
      assert ch.url == "https://example.com/series/my-series/givs1y5"
    end

    test "does not include content field in returned map" do
      input = chapter_list_input([make_chapter(%{"content" => "Once upon a time..."})])
      assert {:ok, [ch]} = Rapid.parse_chapter_list(input)
      refute Map.has_key?(ch, :content)
    end

    test "result sorted ascending by chapter_number" do
      chapters = [
        make_chapter(%{"chapter_number" => 3, "slug" => "ch-3"}),
        make_chapter(%{"chapter_number" => 1, "slug" => "ch-1"}),
        make_chapter(%{"chapter_number" => 2, "slug" => "ch-2"})
      ]

      assert {:ok, result} = Rapid.parse_chapter_list(chapter_list_input(chapters))
      numbers = Enum.map(result, & &1.chapter_number)
      assert numbers == [1, 2, 3]
    end

    test "each chapter has required fields" do
      input = chapter_list_input([make_chapter()])
      assert {:ok, [ch]} = Rapid.parse_chapter_list(input)
      assert is_integer(ch.chapter_number)
      assert is_binary(ch.title)
      assert is_binary(ch.url)
    end
  end

  # ── fetch_chapter_content/1 ────────────────────────────────────────────────

  describe "fetch_chapter_content/1" do
    setup do
      System.put_env("FLARESOLVERR_URL", "http://localhost")
      on_exit(fn -> System.delete_env("FLARESOLVERR_URL") end)
      :ok
    end

    test "calls PostgREST chapters endpoint with slug from URL path" do
      test_pid = self()

      plug = fn conn ->
        send(test_pid, {:request, conn.method, conn.request_path, conn.query_string})
        Plug.Conn.send_resp(conn, 200, ~s([{"content":"chapter text"}]))
      end

      Rapid.fetch_chapter_content("https://example.com/series/my-series/ptdsek5",
        req_options: [plug: plug]
      )

      assert_received {:request, "GET", path, query_string}
      assert path =~ "/api/db/rest/v1/chapters"
      assert query_string =~ "slug=eq.ptdsek5"
      assert query_string =~ "select=content"
    end

    test "includes apikey header in direct request" do
      test_pid = self()

      plug = fn conn ->
        send(test_pid, {:headers, conn.req_headers})
        Plug.Conn.send_resp(conn, 200, ~s([{"content":"text"}]))
      end

      Rapid.fetch_chapter_content("https://example.com/series/my-series/ptdsek5",
        req_options: [plug: plug]
      )

      assert_received {:headers, headers}
      assert Enum.any?(headers, fn {k, v} -> k == "apikey" && v == "anon_placeholder" end)
    end

    test "falls back to FlareSolverr via :auto backend when direct returns 403" do
      test_pid = self()
      call_count = :counters.new(1, [:atomics])

      plug = fn conn ->
        :counters.add(call_count, 1, 1)
        n = :counters.get(call_count, 1)
        send(test_pid, {:call, n, conn.method})

        if n == 1 do
          Plug.Conn.send_resp(conn, 403, "Forbidden")
        else
          response =
            Jason.encode!(%{
              "solution" => %{"response" => ~s([{"content":"via flaresolverr"}])}
            })

          Plug.Conn.send_resp(conn, 200, response)
        end
      end

      assert {:ok, _body} =
               Rapid.fetch_chapter_content("https://example.com/series/my-series/ptdsek5",
                 req_options: [plug: plug]
               )

      assert_received {:call, 1, "GET"}
      assert_received {:call, 2, "POST"}
    end

    test "returns raw JSON binary from response" do
      plug = fn conn ->
        Plug.Conn.send_resp(conn, 200, ~s([{"content":"chapter text here"}]))
      end

      assert {:ok, body} =
               Rapid.fetch_chapter_content("https://example.com/series/my-series/ptdsek5",
                 req_options: [plug: plug]
               )

      assert body == ~s([{"content":"chapter text here"}])
    end
  end

  # ── fetch_cover/1 (task 4.5) ───────────────────────────────────────────────

  describe "fetch_cover/1" do
    test "makes a direct GET to the absolute cover URL" do
      test_pid = self()

      plug = fn conn ->
        send(test_pid, {:path, conn.request_path})
        Plug.Conn.send_resp(conn, 200, <<137, 80, 78, 71>>)
      end

      Rapid.fetch_cover("http://localhost/assets/cover.png", req_options: [plug: plug])

      assert_received {:path, "/assets/cover.png"}
    end

    test "returns {:ok, binary, ext} on success" do
      plug = fn conn ->
        Plug.Conn.send_resp(conn, 200, "image-bytes")
      end

      assert {:ok, "image-bytes", "png"} =
               Rapid.fetch_cover("http://localhost/covers/img.png", req_options: [plug: plug])
    end

    test "returns {:error, {:http_error, 403}} on 403" do
      plug = fn conn ->
        Plug.Conn.send_resp(conn, 403, "Forbidden")
      end

      assert {:error, {:http_error, 403}} =
               Rapid.fetch_cover("http://localhost/covers/secret.png", req_options: [plug: plug])
    end
  end

  describe "parse_chapter_content/1" do
    # legacy v1 — HTML page parsing

    test "v1 HTML: paragraphs joined by double newline" do
      html = fixture("rapid_chapter_content.html")

      assert {:ok, content} = Rapid.parse_chapter_content(html)

      assert content =~
               "The world I woke up in was nothing like the one I had left.\n\nI was"
    end

    test "v1 HTML: em tags converted to markdown italic" do
      html = fixture("rapid_chapter_content.html")

      assert {:ok, content} = Rapid.parse_chapter_content(html)
      assert content =~ "*confused*"
    end

    test "v1 HTML: strong tags converted to markdown bold" do
      html = fixture("rapid_chapter_content.html")

      assert {:ok, content} = Rapid.parse_chapter_content(html)
      assert content =~ "**reincarnated**"
    end

    test "v1 HTML: empty/whitespace-only paragraphs omitted" do
      html = fixture("rapid_chapter_content.html")

      assert {:ok, content} = Rapid.parse_chapter_content(html)

      paragraphs = String.split(content, "\n\n")

      assert Enum.all?(paragraphs, fn p -> String.trim(p) != "" end),
             "Expected no blank paragraphs, got: #{inspect(paragraphs)}"
    end

    # v2 — PostgREST JSON parsing

    test "v2 JSON: extracts content from PostgREST array" do
      raw = ~s([{"content":"Once upon a time..."}])
      assert {:ok, "Once upon a time..."} = Rapid.parse_chapter_content(raw)
    end

    test "v2 JSON: returns {:error, :chapter_not_found} for empty array" do
      assert {:error, :chapter_not_found} = Rapid.parse_chapter_content("[]")
    end

    test "v2 JSON: returns {:error, :invalid_input} for invalid JSON" do
      assert {:error, :invalid_input} = Rapid.parse_chapter_content("[not valid json")
    end

    test "v2 JSON: returns {:error, :invalid_input} when content key is missing" do
      assert {:error, :invalid_input} = Rapid.parse_chapter_content(~s([{"other":"field"}]))
    end

    # format detection

    test "format detection: input starting with [ uses JSON parser (v2)" do
      raw = ~s([{"content":"json content"}])
      assert {:ok, "json content"} = Rapid.parse_chapter_content(raw)
    end

    test "format detection: HTML input uses HTML parser (v1)" do
      html = fixture("rapid_chapter_content.html")
      assert {:ok, content} = Rapid.parse_chapter_content(html)
      # HTML parser returns markdown, not raw JSON
      refute content =~ ~s({"content":)
    end

    test "format detection: leading whitespace before [ still uses JSON parser" do
      raw = "  \n" <> ~s([{"content":"trimmed json"}])
      assert {:ok, "trimmed json"} = Rapid.parse_chapter_content(raw)
    end
  end

  describe "fetch_queue/0" do
    test "returns :rapid_fetch" do
      assert Rapid.fetch_queue() == :rapid_fetch
    end
  end
end

defmodule RpdReader.Scrapper.HttpClientTest do
  use ExUnit.Case, async: true

  alias RpdReader.Scrapper.HttpClient

  describe "get(:direct, url)" do
    test "uses Chrome User-Agent header in the request" do
      # We use Req's test adapter to inspect what headers were sent
      test_pid = self()

      plug = fn conn ->
        send(test_pid, {:request_headers, conn.req_headers})
        Plug.Conn.send_resp(conn, 200, "ok")
      end

      {:ok, _} = HttpClient.get(:direct, "http://localhost/page", req_options: [plug: plug])

      assert_received {:request_headers, headers}

      {_key, ua} =
        Enum.find(headers, fn {k, _v} -> String.downcase(k) == "user-agent" end)

      assert ua =~ "Chrome"
    end

    test "returns {:ok, body} on 200 response" do
      plug = fn conn -> Plug.Conn.send_resp(conn, 200, "page content") end

      assert {:ok, "page content"} =
               HttpClient.get(:direct, "http://localhost/page", req_options: [plug: plug])
    end

    test "returns {:error, _} when request fails" do
      plug = fn conn -> Plug.Conn.send_resp(conn, 500, "server error") end

      assert {:error, _} =
               HttpClient.get(:direct, "http://localhost/page", req_options: [plug: plug])
    end
  end

  describe "post(:direct, url, body)" do
    test "sends a POST request with Chrome User-Agent header" do
      test_pid = self()

      plug = fn conn ->
        send(test_pid, {:request, conn.method, conn.req_headers})
        Plug.Conn.send_resp(conn, 200, "ok")
      end

      {:ok, _} =
        HttpClient.post(:direct, "http://localhost/action", "payload", req_options: [plug: plug])

      assert_received {:request, "POST", headers}

      {_key, ua} =
        Enum.find(headers, fn {k, _v} -> String.downcase(k) == "user-agent" end)

      assert ua =~ "Chrome"
    end

    test "returns {:ok, body} on 200 response" do
      plug = fn conn -> Plug.Conn.send_resp(conn, 200, "response body") end

      assert {:ok, "response body"} =
               HttpClient.post(:direct, "http://localhost/action", "", req_options: [plug: plug])
    end

    test "returns {:error, {:http_error, 403}} on 403 response" do
      plug = fn conn -> Plug.Conn.send_resp(conn, 403, "Forbidden") end

      assert {:error, {:http_error, 403}} =
               HttpClient.post(:direct, "http://localhost/secret", "", req_options: [plug: plug])
    end
  end

  describe "get(:auto, url)" do
    setup do
      System.put_env("FLARESOLVERR_URL", "http://localhost")
      on_exit(fn -> System.delete_env("FLARESOLVERR_URL") end)
      :ok
    end

    test "returns direct result without contacting FlareSolverr on 200" do
      call_count = :counters.new(1, [:atomics])

      plug = fn conn ->
        :counters.add(call_count, 1, 1)
        Plug.Conn.send_resp(conn, 200, "direct response")
      end

      assert {:ok, "direct response"} =
               HttpClient.get(:auto, "http://localhost/page", req_options: [plug: plug])

      assert :counters.get(call_count, 1) == 1
    end

    test "falls back to FlareSolverr and returns its result when direct returns 403" do
      test_pid = self()
      call_count = :counters.new(1, [:atomics])

      plug = fn conn ->
        :counters.add(call_count, 1, 1)
        n = :counters.get(call_count, 1)
        send(test_pid, {:call, n, conn.method})

        if n == 1 do
          Plug.Conn.send_resp(conn, 403, "Forbidden")
        else
          response = Jason.encode!(%{"solution" => %{"response" => "flaresolverr body"}})
          Plug.Conn.send_resp(conn, 200, response)
        end
      end

      assert {:ok, "flaresolverr body"} =
               HttpClient.get(:auto, "http://localhost/page", req_options: [plug: plug])

      assert_received {:call, 1, "GET"}
      assert_received {:call, 2, "POST"}
    end

    test "falls back to FlareSolverr when direct returns 503" do
      call_count = :counters.new(1, [:atomics])

      plug = fn conn ->
        :counters.add(call_count, 1, 1)
        n = :counters.get(call_count, 1)

        if n == 1 do
          Plug.Conn.send_resp(conn, 503, "Service Unavailable")
        else
          response = Jason.encode!(%{"solution" => %{"response" => "fallback body"}})
          Plug.Conn.send_resp(conn, 200, response)
        end
      end

      assert {:ok, "fallback body"} =
               HttpClient.get(:auto, "http://localhost/page", req_options: [plug: plug])

      assert :counters.get(call_count, 1) == 2
    end

    test "returns error without fallback when direct returns 404" do
      call_count = :counters.new(1, [:atomics])

      plug = fn conn ->
        :counters.add(call_count, 1, 1)
        Plug.Conn.send_resp(conn, 404, "Not Found")
      end

      assert {:error, {:http_error, 404}} =
               HttpClient.get(:auto, "http://localhost/missing", req_options: [plug: plug])

      assert :counters.get(call_count, 1) == 1
    end

    test "returns error without fallback when direct returns 500" do
      call_count = :counters.new(1, [:atomics])

      plug = fn conn ->
        :counters.add(call_count, 1, 1)
        Plug.Conn.send_resp(conn, 500, "Server Error")
      end

      assert {:error, {:http_error, 500}} =
               HttpClient.get(:auto, "http://localhost/error", req_options: [plug: plug])

      assert :counters.get(call_count, 1) == 1
    end
  end

  describe "get(:flaresolverr, url)" do
    test "POSTs to FLARESOLVERR_URL/v1 with correct body" do
      test_pid = self()

      plug = fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        send(test_pid, {:request, conn.method, conn.request_path, body})
        response = Jason.encode!(%{"solution" => %{"response" => "<html>solved</html>"}})
        Plug.Conn.send_resp(conn, 200, response)
      end

      System.put_env("FLARESOLVERR_URL", "http://localhost")

      {:ok, _} =
        HttpClient.get(:flaresolverr, "https://cloudflare-site.com/page",
          req_options: [plug: plug]
        )

      assert_received {:request, "POST", "/v1", body}
      decoded = Jason.decode!(body)
      assert decoded["cmd"] == "request.get"
      assert decoded["url"] == "https://cloudflare-site.com/page"
      assert decoded["maxTimeout"] == 60_000
    end

    test "returns {:ok, response_body} from solution.response" do
      plug = fn conn ->
        response = Jason.encode!(%{"solution" => %{"response" => "<html>page</html>"}})
        Plug.Conn.send_resp(conn, 200, response)
      end

      System.put_env("FLARESOLVERR_URL", "http://localhost")

      assert {:ok, "<html>page</html>"} =
               HttpClient.get(:flaresolverr, "https://example.com", req_options: [plug: plug])
    end

    test "extracts JSON from <pre> tag when Chrome wraps JSON API response in browser HTML" do
      # Chrome's built-in JSON viewer renders a JSON API response as HTML,
      # placing the raw JSON inside a <pre> tag. FlareSolverr's Chrome returns
      # this HTML in solution.response instead of the raw JSON body.
      browser_html =
        ~s(<html><head><meta charset="utf-8"></head><body>) <>
          ~s(<pre>[{"id":"abc123"}]</pre>) <>
          ~s(<div class="json-formatter-container"></div></body></html>)

      plug = fn conn ->
        response = Jason.encode!(%{"solution" => %{"response" => browser_html}})
        Plug.Conn.send_resp(conn, 200, response)
      end

      System.put_env("FLARESOLVERR_URL", "http://localhost")

      assert {:ok, body} =
               HttpClient.get(:flaresolverr, "https://example.com/api/data",
                 req_options: [plug: plug]
               )

      assert body == ~s([{"id":"abc123"}])
    end

    test "returns full HTML body unchanged when no <pre> tag is present" do
      # Non-JSON pages (e.g. a series HTML page) returned by FlareSolverr should
      # not be modified — only the browser-rendered JSON pattern is unwrapped.
      html_page = "<html><body><h1>Series page</h1><p>Content</p></body></html>"

      plug = fn conn ->
        response = Jason.encode!(%{"solution" => %{"response" => html_page}})
        Plug.Conn.send_resp(conn, 200, response)
      end

      System.put_env("FLARESOLVERR_URL", "http://localhost")

      assert {:ok, ^html_page} =
               HttpClient.get(:flaresolverr, "https://example.com/series/foo",
                 req_options: [plug: plug]
               )
    end

    test "returns {:error, _} when solution key is missing" do
      plug = fn conn ->
        response = Jason.encode!(%{"status" => "error", "message" => "timeout"})
        Plug.Conn.send_resp(conn, 200, response)
      end

      System.put_env("FLARESOLVERR_URL", "http://localhost")

      assert {:error, _} =
               HttpClient.get(:flaresolverr, "https://example.com", req_options: [plug: plug])
    end

    test "returns {:error, :flaresolverr_url_not_configured} when env var unset" do
      System.delete_env("FLARESOLVERR_URL")

      assert {:error, :flaresolverr_url_not_configured} =
               HttpClient.get(:flaresolverr, "https://example.com")
    end

    test "includes custom headers in FlareSolverr payload when provided" do
      test_pid = self()

      plug = fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        send(test_pid, {:body, body})
        response = Jason.encode!(%{"solution" => %{"response" => "ok"}})
        Plug.Conn.send_resp(conn, 200, response)
      end

      System.put_env("FLARESOLVERR_URL", "http://localhost")

      HttpClient.get(:flaresolverr, "https://example.com/page",
        req_options: [headers: [{"apikey", "tok"}], plug: plug]
      )

      assert_received {:body, body}
      decoded = Jason.decode!(body)
      assert decoded["headers"] == %{"apikey" => "tok"}
    end

    test "omits headers key from FlareSolverr payload when no custom headers given" do
      test_pid = self()

      plug = fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        send(test_pid, {:body, body})
        response = Jason.encode!(%{"solution" => %{"response" => "ok"}})
        Plug.Conn.send_resp(conn, 200, response)
      end

      System.put_env("FLARESOLVERR_URL", "http://localhost")

      HttpClient.get(:flaresolverr, "https://example.com/page", req_options: [plug: plug])

      assert_received {:body, body}
      decoded = Jason.decode!(body)
      refute Map.has_key?(decoded, "headers")
    end
  end
end

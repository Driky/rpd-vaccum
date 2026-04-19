## MODIFIED Requirements

### Requirement: HttpClient abstracts direct, FlareSolverr, and auto HTTP backends
The system SHALL provide `RpdReader.Scrapper.HttpClient` with a `get/3` function accepting
a backend atom (`:direct`, `:flaresolverr`, or `:auto`) and a URL. The `:direct` backend
SHALL use `Req.get/2` with a Chrome User-Agent header. The `:flaresolverr` backend SHALL
POST to the URL configured in `FLARESOLVERR_URL` env var using the FlareSolverr v1 API
format and extract the `solution.response` field from the JSON response. The `:auto` backend
SHALL try `:direct` first and fall back to `:flaresolverr` when the direct attempt returns
HTTP 403 or 503, or fails with a connection-level error; it SHALL NOT fall back on 404, 500,
or other definitive HTTP errors. All backends SHALL return
`{:ok, body :: binary()} | {:error, reason}`.

#### Scenario: Direct backend issues Req GET
- **WHEN** `HttpClient.get(:direct, "https://example.com/page")` is called
- **THEN** a GET request is made to the URL with a Chrome-like User-Agent header

#### Scenario: FlareSolverr backend POSTs to solver
- **WHEN** `HttpClient.get(:flaresolverr, "https://cloudflare-site.com/page")` is called
- **THEN** a POST request is made to `FLARESOLVERR_URL <> "/v1"` with body
  `{"cmd":"request.get","url":"https://cloudflare-site.com/page","maxTimeout":60000}`

#### Scenario: FlareSolverr returns page body
- **WHEN** FlareSolverr responds with `{"solution": {"response": "<html>...</html>"}}`
- **THEN** `HttpClient.get/2` returns `{:ok, "<html>...</html>"}`

#### Scenario: FlareSolverr error returned as error tuple
- **WHEN** the FlareSolverr service responds with a non-200 status or missing `solution`
- **THEN** `HttpClient.get/2` returns `{:error, reason}`

#### Scenario: Missing FLARESOLVERR_URL raises at config time
- **WHEN** `FLARESOLVERR_URL` env var is not set and a FlareSolverr request is attempted
- **THEN** the application raises a clear configuration error (not a cryptic nil error)

#### Scenario: Auto backend returns direct result when direct succeeds
- **WHEN** `HttpClient.get(:auto, url)` is called and the direct GET returns HTTP 200
- **THEN** `{:ok, body}` from the direct call is returned without contacting FlareSolverr

#### Scenario: Auto backend falls back to FlareSolverr on 403
- **WHEN** `HttpClient.get(:auto, url)` is called and the direct GET returns HTTP 403
- **THEN** the request is retried via the `:flaresolverr` backend and its result is returned

#### Scenario: Auto backend falls back to FlareSolverr on 503
- **WHEN** `HttpClient.get(:auto, url)` is called and the direct GET returns HTTP 503
- **THEN** the request is retried via the `:flaresolverr` backend and its result is returned

#### Scenario: Auto backend does not fall back on 404
- **WHEN** `HttpClient.get(:auto, url)` is called and the direct GET returns HTTP 404
- **THEN** `{:error, {:http_error, 404}}` is returned immediately without contacting FlareSolverr

#### Scenario: Auto backend does not fall back on 500
- **WHEN** `HttpClient.get(:auto, url)` is called and the direct GET returns HTTP 500
- **THEN** `{:error, {:http_error, 500}}` is returned immediately without contacting FlareSolverr

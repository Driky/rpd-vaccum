## MODIFIED Requirements

### Requirement: JobsLive displays all scrape jobs with status and type
The system SHALL provide a `RpdReaderWeb.JobsLive` LiveView mounted at `/jobs` (auth
required). It SHALL display a paginated list of Oban jobs related to scraping, showing for
each: job type (worker module short name), current state (`available | executing | completed
| retryable | discarded`), series slug (if applicable), attempt count (`N/max_attempts`),
inserted_at, and scheduled_at for retryable jobs. The list SHALL default to descending
insertion order. The worker filter prefix used to identify scrape jobs SHALL be
`"RpdReader.Scrapper.Workers."` (without `"Elixir."` prefix, matching how Oban stores
module names via `inspect/1`).

#### Scenario: Job list shows all scrape job types
- **WHEN** a user navigates to `/jobs`
- **THEN** they see rows for ScrapeSeriesPage, FetchChapterContent, ParseChapterContent,
  StoreChapterContent, and all other scrape worker types present in Oban

#### Scenario: Worker prefix matches Oban storage format
- **WHEN** Oban jobs exist with worker `"RpdReader.Scrapper.Workers.ScrapeSeriesPage"`
- **THEN** the jobs page lists them (the LIKE filter uses `"RpdReader.Scrapper.Workers.%"`)

#### Scenario: Discarded job shows failed badge with retry count
- **WHEN** an Oban job is in `discarded` state after 5 attempts
- **THEN** the row shows a "Failed" badge and `5/5` attempt count

### Requirement: ScrapperLive subscribes to PubSub exactly once per scrape
`ScrapperLive` SHALL subscribe to `"scrape:job:#{coordinator_job_id}"` exactly once per
active scrape. The subscription SHALL be established in `handle_params/3` (when `job_id`
is present in URL params). The `handle_event` callbacks for `scrape`, `rescrape`, and
`scrape_with_new_url` SHALL NOT call `Phoenix.PubSub.subscribe` — they push-patch to the
URL with the new job id, which triggers `handle_params` to subscribe. Duplicate subscriptions
cause every PubSub message to be received twice, doubling all log lines.

#### Scenario: Log lines appear exactly once per event
- **WHEN** a scrape is submitted via the form and a child worker broadcasts one log line
- **THEN** exactly one copy of that log line appears in the scrape log panel

#### Scenario: handle_params establishes the subscription
- **WHEN** the URL changes to `/scrapper?job_id=42` (via push_patch from handle_event)
- **THEN** `handle_params` subscribes to `"scrape:job:42"` exactly once

#### Scenario: Navigating to an already-active scrape does not double-subscribe
- **WHEN** a user reloads the scrapper page with `?job_id=42` already in the URL
- **THEN** the LiveView subscribes once and receives each log line exactly once

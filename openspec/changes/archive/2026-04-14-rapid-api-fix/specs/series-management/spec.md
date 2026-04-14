## MODIFIED Requirements

### Requirement: SeriesManagementLive upload modal uses async Oban job

The PDF upload modal in `SeriesManagementLive` SHALL operate in two steps:

**Step 1 — form**: user selects a PDF file and enters the chapter number (and volume number
for volumed series), then submits. On submit, the LiveView SHALL:
1. Copy the Phoenix temp file to a stable path (via `File.cp/2`) within
   `consume_uploaded_entries`
2. Enqueue an `ImportPdfChapter` Oban job with `series_id`, chapter number args, and
   the copied file path
3. Subscribe to the `"scrape:job:<job_id>"` PubSub topic
4. Assign `pdf_job_id`, `pdf_log: []`, and `pdf_status: :running`

**Step 2 — log view**: the modal transitions to show streaming job logs. The LiveView SHALL
handle PubSub messages:
- `{:scrape_log, _, %{message: msg}}` — append `msg` to `pdf_log`
- `{:job_state, _, :completed}` — set `pdf_status: {:done, :ok}`, refresh `series` list
- `{:job_state, _, :discarded}` — set `pdf_status: {:done, :error}`

The modal SHALL show a running cursor animation while `pdf_status == :running`, a success
banner when `{:done, :ok}`, and an error banner when `{:done, :error}`. The Close button
SHALL be enabled only when `pdf_status` is `{:done, _}`.

The synchronous `process_upload` / `confirm_chapter` path (with preview step) SHALL be
removed. Batch upload is out of scope; `allow_upload` remains limited to one file entry.

#### Scenario: submit enqueues job and subscribes
- **WHEN** user submits the upload form with a valid PDF and chapter number
- **THEN** `ImportPdfChapter` is enqueued, LiveView subscribes to the job's PubSub channel,
  and `pdf_status` is set to `:running`

#### Scenario: log messages stream to modal
- **WHEN** the job broadcasts `{:scrape_log, _, %{message: "Extracting PDF…"}}`
- **THEN** the message appears in the modal log viewer

#### Scenario: success closes and refreshes
- **WHEN** the job broadcasts `{:job_state, _, :completed}`
- **THEN** `pdf_status` becomes `{:done, :ok}`, the series list is refreshed, and the
  Close button becomes enabled

#### Scenario: failure shows error banner
- **WHEN** the job broadcasts `{:job_state, _, :discarded}`
- **THEN** `pdf_status` becomes `{:done, :error}` and an error banner is shown with the
  log visible for diagnosis

## MODIFIED Requirements

### Requirement: PubSub broadcasts job log and status events
When any scrape Oban worker appends a log line, it SHALL:
1. Insert a row into `scrape_job_logs`.
2. Broadcast `{:scrape_log, job_id, %{message: m, level: l, logged_at: t}}` on PubSub
   topic `"scrape:job:#{job_id}"`.
When a job transitions state (executing → completed, retryable, discarded), the system
SHALL broadcast `{:job_state, job_id, new_state}` on the same topic.
The `level` field in the broadcast payload SHALL be one of `info | success | warn | error`.

#### Scenario: Log broadcast matches DB write
- **WHEN** a worker logs "fetching chapter 42"
- **THEN** a DB row is inserted AND a PubSub message is broadcast before the function returns

#### Scenario: State change broadcast on completion
- **WHEN** an Oban job transitions to `completed`
- **THEN** `{:job_state, job_id, :completed}` is broadcast on `"scrape:job:#{job_id}"`

#### Scenario: Broadcast payload includes level
- **WHEN** a worker logs a success message
- **THEN** the PubSub payload `%{level: "success", message: …}` is received by subscribers

## ADDED Requirements

### Requirement: All pipeline workers log their key operations
Every Oban worker in the scrapper pipeline SHALL emit at least one log line per successful
operation using `WorkerHelper.log/4`. The minimum logging contract per worker is:

| Worker | Required log entries |
|---|---|
| `FetchSeriesMeta` | action start (URL), raw stored (id) |
| `ParseSeriesMeta` | parsed result (title) |
| `StoreSeriesMeta` | stored to catalog |
| `FetchCover` | action start (URL), raw stored (id, ext, KB) |
| `StoreCover` | written to disk (path) |
| `FetchChapterList` | action start (URL), raw stored (id) |
| `ParseChapterList` | parsed (N chapters) |
| `SpawnChapterFetch` | summary (N new, M existing → spawning N jobs) |
| `store_chapter_inline` | per chapter: stored inline (chapter_number, word_count) |
| `FetchChapterContent` | action start (chapter_number, URL), raw stored (id) |
| `ParseChapterContent` | parsed (chapter_number, word_count) |
| `StoreChapterContent` | saved to catalog (chapter_number) |

All log calls SHALL use `coordinator_job_id` as the fourth argument so child worker logs
appear on the coordinator's PubSub topic.

#### Scenario: ParseSeriesMeta logs the parsed title
- **WHEN** `ParseSeriesMeta` completes successfully
- **THEN** a `scrape_job_logs` row is inserted with the series title and level `success`

#### Scenario: ParseChapterList logs chapter count
- **WHEN** `ParseChapterList` completes successfully
- **THEN** a `scrape_job_logs` row is inserted containing the number of chapters found

#### Scenario: SpawnChapterFetch logs new vs existing summary
- **WHEN** `SpawnChapterFetch` processes a chapter list of 384 total chapters where 12 already exist
- **THEN** a `scrape_job_logs` row is inserted indicating 372 new and 12 existing

#### Scenario: store_chapter_inline logs word count per chapter
- **WHEN** `SpawnChapterFetch` stores a chapter inline with 1 832 words
- **THEN** a `scrape_job_logs` row is inserted for that chapter number with word count

#### Scenario: StoreChapterContent logs after catalog write
- **WHEN** `StoreChapterContent` successfully writes a chapter to the catalog
- **THEN** a `scrape_job_logs` row is inserted indicating the chapter was saved

#### Scenario: StoreCover logs the disk path
- **WHEN** `StoreCover` writes the cover file to disk
- **THEN** a `scrape_job_logs` row is inserted containing the file path

### Requirement: Log messages use a structured [Category] format
Every log message emitted by a scrapper worker SHALL follow the format
`[Category] verb details` where `Category` is a human-readable label for the operation
domain (e.g. `Series meta`, `Chapter list`, `Cover`, `Chapter N`).
Examples:
- `[Series meta] Fetching from https://…`
- `[Series meta] Parsed — "2000 Years of Magic History in My Head"`
- `[Chapter list] Parsed 384 chapters`
- `[Cover] Stored (id=672, ext=png, 43 KB)`
- `[Chapter 42] Stored inline (1 832 words)`
- `[Chapter 42] Fetching from https://…`

#### Scenario: FetchSeriesMeta log matches format
- **WHEN** `FetchSeriesMeta` logs the series URL
- **THEN** the message starts with `[Series meta] ` (bracket, category, space)

#### Scenario: SpawnChapterFetch inline log matches format
- **WHEN** `store_chapter_inline` logs chapter 7 completion
- **THEN** the message matches `[Chapter 7] Stored inline (…words)`

### Requirement: Log viewer renders level-coloured entries with a per-entry start marker
The `log_viewer/1` component SHALL render each log entry with:
- A `›` (U+203A right-pointing angle quotation mark) prefix character styled in the entry's
  level colour.
- Entry text coloured by level: blue (`#3b82f6`) for `info`, green (`#22c55e`) for
  `success`, amber (`#f59e0b`) for `warn`, red (`#ef4444`) for `error`.
- All entries displayed left-aligned in the existing monospace scrollable panel.

The `level` value SHALL be threaded end-to-end:
- `JobQueries.load_job_logs/1` SHALL return `[%{level: String.t(), message: String.t()}]`.
- `ScrapperLive` and `JobsLive` `handle_info` callbacks SHALL store `%{level, message}` maps
  in the socket assigns (not plain strings).
- `log_viewer/1` attr `log` SHALL be typed as a list of maps with `:level` and `:message` keys.

#### Scenario: info log entry rendered in blue
- **WHEN** a log entry with level `info` is displayed in the log viewer
- **THEN** the `›` marker and text are rendered in blue (`#3b82f6`)

#### Scenario: success log entry rendered in green
- **WHEN** a log entry with level `success` is displayed in the log viewer
- **THEN** the `›` marker and text are rendered in green (`#22c55e`)

#### Scenario: error log entry rendered in red
- **WHEN** a log entry with level `error` is displayed in the log viewer
- **THEN** the `›` marker and text are rendered in red (`#ef4444`)

#### Scenario: warn log entry rendered in amber
- **WHEN** a log entry with level `warn` is displayed in the log viewer
- **THEN** the `›` marker and text are rendered in amber (`#f59e0b`)

#### Scenario: Historical info entries render without error
- **WHEN** the log viewer displays a historical log entry with level `info` from before
  this change (which may be a completion message)
- **THEN** it renders in blue without error; no special case needed

#### Scenario: load_job_logs returns level with each message
- **WHEN** `JobQueries.load_job_logs/1` is called for a coordinator job
- **THEN** it returns a list of maps each containing both `:level` and `:message` keys

#### Scenario: Per-entry marker distinguishes entries from line wraps
- **WHEN** a log message is long enough to wrap in the log viewer
- **THEN** the wrapped continuation has no `›` prefix; only the first line of each entry
  starts with `›`

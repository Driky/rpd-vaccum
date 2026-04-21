## Why

When the admin operations panel dispatches `chapter_list + fetch` (or `series_meta + fetch`) via `OperationDispatcher`, the `adapter_module` arg is never included in the Oban job args, causing all four fetch workers to crash at `nil |> String.to_existing_atom()` before writing a single log line. The crash is invisible to the operator: Oban retries silently, the coordinator's PubSub channel receives nothing, and the admin log viewer shows no error. The operator must dig into the Oban job detail page to find the error.

## What Changes

- **OperationDispatcher** resolves `adapter_module` from `source_url` via `AdapterRegistry.for_url/1` when the arg is absent, mirroring what `ScrapeSeriesPage` already does.
- **Four fetch workers** (`FetchChapterList`, `FetchSeriesMeta`, `FetchCover`, `FetchChapterContent`) gain a nil-guard at the top of `perform/1`: log an error, broadcast `:discarded` to the coordinator channel, and return `{:error, "missing adapter_module"}` before crashing.
- **New `ObanJobNotifier` GenServer** attaches a `:telemetry` handler for `[:oban, :job, :exception]`. When a job reaches `:discard` state (all retries exhausted) and its args contain `coordinator_job_id`, it broadcasts a `{:scrape_log, …}` error entry and a `{:job_state, …, :discarded}` event to the coordinator's PubSub channel.
- **`Application`** supervision tree starts `ObanJobNotifier` after Oban.

## Capabilities

### New Capabilities

- `oban-discard-notifier`: Telemetry-driven GenServer that forwards Oban discard events to the coordinator's PubSub channel so the admin log viewer surfaces permanently failed jobs.

### Modified Capabilities

- `job-based-scrapping`: `OperationDispatcher` MUST resolve `adapter_module` from `source_url` when absent; fetch workers MUST validate `adapter_module` is non-nil before use.
- `scrape-observability`: Discard events from child jobs MUST appear in the coordinator's log viewer, including when the job crashed before any explicit broadcast.

## Impact

- `reader/lib/rpd_reader/scrapper/workers/operation_dispatcher.ex`
- `reader/lib/rpd_reader/scrapper/workers/fetch_chapter_list.ex`
- `reader/lib/rpd_reader/scrapper/workers/fetch_series_meta.ex`
- `reader/lib/rpd_reader/scrapper/workers/fetch_cover.ex`
- `reader/lib/rpd_reader/scrapper/workers/fetch_chapter_content.ex`
- `reader/lib/rpd_reader/scrapper/oban_job_notifier.ex` (new)
- `reader/lib/rpd_reader/application.ex`
- Corresponding test files for all of the above

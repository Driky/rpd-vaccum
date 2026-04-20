## 1. OperationDispatcher — adapter resolution

- [x] 1.1 RED: write test `OperationDispatcher chapter_list + fetch without adapter_module resolves adapter from source_url`
- [x] 1.2 GREEN: in `OperationDispatcher.perform/1`, resolve `adapter_module` from `source_url` via `AdapterRegistry.for_url/1 |> to_string()` when `args["adapter_module"]` is nil

## 2. Fetch worker nil guards

- [x] 2.1 RED: write test `FetchChapterList nil adapter_module returns {:error, "missing adapter_module"}, logs error, broadcasts :discarded`
- [x] 2.2 GREEN: add nil guard at top of `FetchChapterList.perform/1`
- [x] 2.3 RED: write test `FetchSeriesMeta nil adapter_module returns {:error, …}, logs error`
- [x] 2.4 GREEN: add nil guard at top of `FetchSeriesMeta.perform/1`
- [x] 2.5 RED: write test `FetchCover nil adapter_module returns {:error, …}, logs error`
- [x] 2.6 GREEN: add nil guard at top of `FetchCover.perform/1`
- [x] 2.7 RED: write test `FetchChapterContent nil adapter_module returns {:error, …}, logs error`
- [x] 2.8 GREEN: add nil guard at top of `FetchChapterContent.perform/1`

## 3. ObanJobNotifier — telemetry-driven discard broadcaster

- [x] 3.1 RED: write tests for `ObanJobNotifier` — discard event broadcasts `:scrape_log` and `:job_state` to coordinator channel; non-discard and no-coordinator cases do nothing
- [x] 3.2 GREEN: implement `RpdReader.Scrapper.ObanJobNotifier` as a GenServer that attaches `[:oban, :job, :exception]` telemetry handler in `init/1`
- [ ] 3.3 Add `RpdReader.Scrapper.ObanJobNotifier` to the Application supervision tree after `{Oban, oban_config()}`

## 1. OperationDispatcher Worker

- [ ] 1.1 Create `RpdReader.Scrapper.Workers.OperationDispatcher` Oban worker
- [ ] 1.2 Define `perform/1` entry point with args: `series_id`, `artifact`, `operation`, `scope`, `chapter_numbers` (optional), `source_url` (optional)
- [ ] 1.3 Route `artifact=chapter_list` + `operation=fetch` → enqueue `FetchChapterList`
- [ ] 1.4 Route `artifact=series_meta` + `operation=fetch` → enqueue `FetchSeriesMeta`
- [ ] 1.5 Route `artifact=series_meta` + `operation=parse` → look up latest raw meta result, enqueue `ParseSeriesMeta`
- [ ] 1.6 Route `artifact=cover` + `operation=fetch` → look up cover_url from latest parsed meta, enqueue `FetchCover`
- [ ] 1.7 Reject `artifact=cover` + `operation=parse` with `{:error, "unsupported: cover has no parse step"}`

## 2. Chapter Fetch Scope Resolution

- [ ] 2.1 For `artifact=chapters, operation=fetch, scope=all`: load all chapter numbers from latest parsed chapter list, enqueue `FetchChapterContent` for each
- [ ] 2.2 For `scope=missing`: query chapters with no `scrape_raw_results` row, enqueue `FetchChapterContent` for each
- [ ] 2.3 For `scope=range`: use `chapter_numbers` arg directly, enqueue `FetchChapterContent` for each

## 3. Chapter Parse Scope Resolution

- [ ] 3.1 For `artifact=chapters, operation=parse, scope=all`: query all chapters with raw results, enqueue `ParseChapterContent`
- [ ] 3.2 For `scope=missing`: query chapters with raw results but no `chapters` catalog row, enqueue `ParseChapterContent`
- [ ] 3.3 For `scope=range`: intersect `chapter_numbers` with chapters that have raw results; skip and log warning for those without

## 4. Fix SpawnChapterFetch Three-Way Routing

- [x] 4.1 Update `SpawnChapterFetch` to check `chapters` table (not just `scrape_raw_results`) for "already done"
- [x] 4.2 Implement three-way check: in `chapters` → skip; has raw but no chapters row → enqueue `ParseChapterContent`; neither → enqueue `FetchChapterContent`
- [x] 4.3 Add log message for each routing decision

## 5. Tests

- [ ] 5.1 Test `chapter_list + fetch` enqueues `FetchChapterList`
- [ ] 5.2 Test `chapters + fetch + all` enqueues one job per chapter
- [ ] 5.3 Test `chapters + fetch + missing` enqueues only chapters without raw results
- [ ] 5.4 Test `chapters + fetch + range` enqueues exactly the specified chapter numbers
- [ ] 5.5 Test `chapters + parse + missing` enqueues chapters with raw but no catalog row
- [ ] 5.6 Test `chapters + parse + range` skips chapters without raw results
- [ ] 5.7 Test `cover + parse` fails with error
- [x] 5.8 Test SpawnChapterFetch three-way routing: catalog row → skip
- [x] 5.9 Test SpawnChapterFetch three-way routing: raw but no catalog → ParseChapterContent
- [x] 5.10 Test SpawnChapterFetch three-way routing: neither → FetchChapterContent

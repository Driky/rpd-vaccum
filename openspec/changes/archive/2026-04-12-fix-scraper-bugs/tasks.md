## 1. Scrapper — Escape angle-bracket text in _convert_inline

- [x] 1.1 Write a test for `_convert_inline` (or `get_chapter_content`) that verifies `&lt;CharacterName&gt;` in source HTML is extracted as `&lt;CharacterName&gt;` in the markdown content (not as a raw angle-bracket sequence)
- [x] 1.2 Update `_convert_inline` in `scrapper/src/scrapper/adapters/madara.py`: escape `<` → `&lt;` and `>` → `&gt;` in `NavigableString` content
- [x] 1.3 Run `uv run ruff check src/` and fix any issues; run full test suite; commit

## 2. Scrapper — Fix `list` CLI command adapter routing

- [x] 2.1 Write a test asserting that `scrapper list <madara-url>` uses `MadaraClient` (parallel to the existing routing test for `scrape`)
- [x] 2.2 Replace `RapidClient()` with `_make_client(url)` in the `list` command at `scrapper/src/scrapper/cli.py:216`
- [x] 2.3 Run `uv run ruff check src/` and full test suite; commit

## 3. Reader — Make upsert_scraped_chapter defensive against Earmark errors

- [x] 3.1 Write a test for `Catalog.upsert_scraped_chapter/2` where the content includes a paragraph-starting `<CharacterName>` sequence; assert the function returns `{:ok, chapter}` (no crash) and the stored `content_html` is non-empty
- [x] 3.2 Replace the bare match `{:ok, content_html, _} = Earmark.as_html(content)` at `catalog.ex:361` with a `case` expression that handles both `:ok` and `:error`, logging via `Logger.warning` on error
- [x] 3.3 Run `mix precommit`; commit

## 4. Reader — Remove duplicate chapter log entry in ScrapperLive

- [x] 4.1 Write (or update) a LiveView test asserting that receiving a `chapter` JSONL event results in exactly one log entry (from the scrapper's own `log` event), not two
- [x] 4.2 Remove the `append_log` call from `handle_chapter_line/2` in `scrapper_live.ex:448`
- [x] 4.3 Run `mix precommit`; commit

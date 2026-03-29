# Scrapper

CLI tool to download chapters from RAPID webnovel (`t87p34ahr7i09lm.live`).

## Usage

```bash
# Scrape all free chapters of a series
uv run scrapper scrape https://t87p34ahr7i09lm.live/series/some-series-slug

# Scrape to a custom output directory
uv run scrapper scrape https://t87p34ahr7i09lm.live/series/some-series-slug --out-dir /path/to/output

# List chapters without downloading
uv run scrapper list https://t87p34ahr7i09lm.live/series/some-series-slug
```

## Output

Chapters are written to `../chapters/{series-slug}/chapter-{nnnn}.md`
relative to the `scrapper/` directory (i.e. `rpd-vaccum/chapters/`).

## Resume support

Already-downloaded chapters are skipped automatically.

## Notes

- Chapters protected by a paywall return HTTP 403 and are logged as errors (not fatal).
- A short delay between requests (default 0.3s) avoids overwhelming the server.
- Run `uv run ruff check src/` to lint before committing.

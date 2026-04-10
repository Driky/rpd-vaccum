## Why

Scraping a series requires re-typing its URL every time, and the scrapper is hardwired to a single site (RAPID). A second translation site (webnoveltranslations.com) hosts chapters not available on RAPID, making multi-site support immediately useful. Saving source URLs eliminates the manual URL lookup and enables one-click re-scraping from series cards.

## What Changes

- **New**: `SiteAdapter` protocol in `scrapper/` — decouples site-specific logic from the CLI
- **New**: `MadaraClient` adapter — HTML scraping for WordPress/Madara theme sites (webnoveltranslations.com and any compatible site)
- **New**: `--slug` flag on `scrapper scrape` — caller can override the slug derived from the URL, solving slug disparity when scraping the same series from different sites
- **New**: `series_sources` DB table — stores each unique URL used to scrape a series
- **New**: `Catalog.add_source_url/2` and `Catalog.list_source_urls/1` — persist and retrieve per-series source URLs
- **Modified**: `ScrapperLive` — series cards gain quick-rescrape buttons (one per saved URL) and a "new URL" inline input; top form behavior unchanged
- **Modified**: `ScrapperLive` — saves the URL to `series_sources` when a `series` JSONL event is received

## Capabilities

### New Capabilities

- `multi-site-scrapping`: Adapter protocol and Madara implementation; `--slug` override flag; URL-based adapter selection in the CLI
- `scrape-source-urls`: Persistence of per-series source URLs; series card rescrape UX

### Modified Capabilities

- `web-scraping`: Two new requirements — `scrapper scrape` accepts `--slug`, and `ScrapperLive` handles rescrape events and saves source URLs

## Impact

- **scrapper/**: new `adapters/` package; `client.py` → `adapters/rapid.py`; `cli.py` updated; `beautifulsoup4` added as dependency
- **reader/**: new migration (`series_sources`); new Ecto schema `SeriesSource`; `Catalog` context extended; `ScrapperLive` UI updated
- **No breaking changes** to the JSONL protocol or existing reader routes

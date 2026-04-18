## 1. JobsLive — extract sub-components

- [x] 1.1 Extract the `:index` branch of `render/1` in `JobsLive` into a `job_list/1` function component (declare all required attrs explicitly)
- [x] 1.2 Extract the `:show` branch of `render/1` in `JobsLive` into a `job_detail/1` function component (declare all required attrs explicitly)
- [x] 1.3 Replace `render/1` body with a thin dispatcher calling `<.job_list ...>` or `<.job_detail ...>` based on `@live_action`
- [ ] 1.4 Run `mix precommit` — confirm tests pass and no compile warnings

## 2. ScrapperLive — split series_card/1

- [ ] 2.1 Extract the header section of `series_card/1` in `ScrapperLive` into `series_card_header/1` (title, format badge, chapter count, source badges)
- [ ] 2.2 Extract the controls section of `series_card/1` into `series_card_controls/1` (scrape form, status banner, log viewer)
- [ ] 2.3 Replace `series_card/1` body with calls to `<.series_card_header ...>` and `<.series_card_controls ...>`
- [ ] 2.4 Run `mix precommit` — confirm tests pass and no compile warnings

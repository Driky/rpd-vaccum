# RPD Reader — Claude Guide

> **Before starting any work in this project, read `AGENTS.md` at the root of the reader project (`reader/AGENTS.md`).**

## Tech Stack

| Layer | Technology |
|-------|-----------|
| Language | Elixir 1.18+ |
| Web framework | Phoenix 1.8.5 |
| Real-time UI | Phoenix LiveView 1.1.0 |
| Markdown parser | Earmark 1.4+ |
| CSS | Tailwind v4 (no config.js), custom properties |
| JS | Vanilla + Phoenix LiveView hooks |
| Linter | Credo (strict) |
| Formatter | `mix format` |

## Architecture

```
chapters/                   ← markdown source (outside this dir, ../chapters/)
lib/
  rpd_reader/
    catalog.ex              ← reads markdown files from disk, converts to HTML
  rpd_reader_web/
    router.ex               ← 3 routes: /, /:series, /:series/:chapter
    live/
      series_live.ex        ← :index (series list) + :show (chapter list)
      chapter_live.ex       ← :show (chapter reader with settings panel)
    components/
      layouts/
        root.html.heex      ← inline prefs script + phx-hook="ReaderPrefs"
        app.html.heex       ← minimal wrapper (flash group only)
      layouts.ex
      core_components.ex    ← Phoenix-generated, don't touch
assets/
  css/app.css               ← Tailwind v4, 5 themes, 5 fonts, reader vars
  js/app.js                 ← ReaderPrefs hook (localStorage)
```

## Routes

| Path | LiveView | Action |
|------|----------|--------|
| `/` | SeriesLive | `:index` |
| `/:series` | SeriesLive | `:show` |
| `/:series/:chapter` | ChapterLive | `:show` |

## Key Patterns

### Chapter loading in `handle_params/3`, not `mount/3`
`push_patch` navigation keeps the LiveView process alive. Loading in `handle_params` means chapter data refreshes on every URL change without remounting, preserving UI state (e.g. settings panel open/closed).

### Adjacent chapter preloading with `assign_async`
```elixir
|> assign_async(:prev_chapter, fn -> {:ok, %{prev_chapter: Catalog.get_chapter(series, n-1)}} end)
|> assign_async(:next_chapter, fn -> {:ok, %{next_chapter: Catalog.get_chapter(series, n+1)}} end)
```
Stale results from a previous chapter are discarded cleanly when `handle_params` resets assigns.

### Settings panel — no server round-trip
Theme/font/size buttons dispatch a CustomEvent; the `ReaderPrefs` hook handles it entirely in JS:
```heex
<button phx-click={JS.dispatch("reader:update-pref", detail: %{key: "theme", value: "sepia"})}>
```

### LocalStorage persistence
`ReaderPrefs` hook (in `assets/js/app.js`) reads/writes `localStorage` keys `reader:theme`, `reader:font`, `reader:fontSize`, `reader:lineHeight`. Applied on `mounted()` and on each `reader:update-pref` event.

### Theme flash prevention
An inline `<script>` in `root.html.heex` runs before CSS loads, applying saved `data-theme` and `data-font` attributes to `<html>`.

### CSS theming
`[data-theme="light|dark|sepia|forest|ocean"]` on `<html>` sets `--reader-bg`, `--reader-surface`, `--reader-fg`, `--reader-fg-muted`, `--reader-border`, `--reader-accent`, `--reader-nav-bg`.

`[data-font="literata|merriweather|inter|open-sans|jetbrains"]` on `<html>` sets `--reader-font`.

## Work Process

- Conventional commits: `feat`, `fix`, `refactor`, `docs`, `chore`, `test`
- Before any commit: `mix precommit` (compile → format → credo --strict → test)
- All public functions need `@moduledoc`, `@doc`, `@spec`
- No Ecto — data comes from filesystem via `Catalog`
- No auth, no database
- `raw/1` is safe for Earmark HTML — we generated it from our own markdown files

## Catalog API

```elixir
Catalog.list_series()       # → [%{slug, title, chapter_count}]
Catalog.list_chapters(slug) # → [%{number, title}]
Catalog.get_chapter(slug, n) # → %{number, title, html} | nil
```

Chapters dir: configured via `Application.get_env(:rpd_reader, :chapters_dir)` in `config/config.exs`.

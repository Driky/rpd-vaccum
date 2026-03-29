# RPD Vacuum

A personal webnovel reader monorepo.

| Directory    | Technology         | Purpose                              |
|--------------|--------------------|--------------------------------------|
| `scrapper/`  | Python, UV         | CLI to scrape chapters from RAPID    |
| `reader/`    | Phoenix, LiveView  | Browser reader app                   |
| `chapters/`  | Markdown files     | Downloaded chapter content           |

## Architecture

- Chapters are stored as `chapters/{series-slug}/chapter-{nnnn}.md`
- The reader reads files from disk — no database
- Reader personalization (theme, font, size, line-height) lives in `localStorage` only — no server state
- Preloading uses LiveView `assign_async` + URL changes via `push_patch`

## Work process

- Conventional commits: `feat:`, `fix:`, `refactor:`, `chore:`, `docs:`
- `scrapper/`: run `uv run ruff check src/` before committing
- `reader/`: run `mix precommit` (compile + format + credo + test) before committing
- No AI authoring lines in commit messages

## Sub-project docs

- Scrapper: `scrapper/README.md`
- Reader: `reader/.claude/CLAUDE.md`

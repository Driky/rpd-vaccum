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
- Always write tests before writing code (TDD).
- When writing tests, do not write all tests at once. Write a small batch of related tests, then the code to make them green. Repeat. Red-green-refactor.
- During spec implementation (e.g. `/opsx:apply`): commit at each TDD step — once after writing the tests, again once they pass. Do not wait until the full spec is implemented.
- After completing each roadmap subsection, run the full test suite and fix any regressions before moving on.
- After creating or modifying any OpenSpec artifact (proposal, design, spec, tasks), commit immediately with `chore(openspec): <description>`.
- When implementing tasks from a spec (`/opsx:apply`): keep `tasks.md` in sync with the code. Mark a task `[x]` and commit `tasks.md` together with the code change that completes it (same commit or the immediately following one). Never let `tasks.md` drift behind the actual implementation.

## Sub-project docs

- Scrapper: `scrapper/README.md`
- Reader: `reader/.claude/CLAUDE.md`

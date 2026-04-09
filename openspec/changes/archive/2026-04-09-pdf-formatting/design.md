## Context

PDF import currently uses `pdftotext -layout` (via `PdfExtractor.Pdftotext`) to extract raw text, then `PdfProcessor.Standard` strips all blank lines and joins the body into a single content string. The result loses two things visible in the source PDF: paragraph breaks and inline formatting (italic, bold).

The `pdftotext` tool is a plain-text extractor with no font metadata — italic/bold detection is structurally impossible with it. The blank-line stripping in `PdfProcessor.Standard` is a separate bug that loses paragraph structure even if the extractor preserved it.

The reader already knows how to invoke the scrapper: `ScrapperLive.scrapper_executable/0` tries `scrapper` on PATH first, falls back to `uv run scrapper`. The new extractor reuses this exact pattern.

## Goals / Non-Goals

**Goals:**
- Preserve paragraph breaks in imported PDF chapters
- Preserve italic and bold inline formatting as markdown markers (`*...*`, `**...**`)
- Remove the `pdftotext` system dependency
- Keep the `PdfExtractor` behaviour and `PdfProcessor` behaviour unchanged (pluggability intact)

**Non-Goals:**
- Handling complex PDF layout (tables, multi-column, images)
- Detecting other formatting signals beyond italic and bold (underline, colour, font size)
- Changing the upload/confirm UI flow in `SeriesManagementLive`

## Decisions

### Decision 1: Replace pdftotext with pymupdf via a scrapper CLI command

**Chosen**: Add `scrapper pdf-extract <path>` command (Python, pymupdf) and a new `PdfExtractor.Pymupdf` in the reader that calls it.

**Alternatives considered**:
- Keep pdftotext, post-process with heuristics to infer italics — fragile, no reliable signal
- Embed a standalone Python script in `reader/priv/scripts/` — duplication, no dependency management
- Use a different Elixir PDF library — none with comparable font-level metadata support

**Rationale**: pymupdf exposes per-span font flags (bit 2 = italic, bit 4 = bold) making detection reliable. Putting the script in the scrapper is consistent with the monorepo pattern (scrapper owns all content extraction), and the reader already has the machinery to invoke it.

### Decision 2: pymupdf outputs plain markdown text (not JSON)

**Chosen**: The script prints text to stdout with `*italic*` and `**bold**` markers, blank lines between blocks. This is the same format `PdfProcessor.Standard` already consumes.

**Alternatives considered**:
- Structured JSON (spans with metadata) — more flexible but requires a new processor or richer parsing; overkill for current needs

**Rationale**: Plain markdown means the processor needs minimal changes — it just stops stripping blank lines. The extractor contract (`{:ok, raw_text}`) is unchanged.

### Decision 3: Delete PdfExtractor.Pdftotext entirely

**Chosen**: Remove the module, its test, and the config entry. Switch `config.exs` default to `PdfExtractor.Pymupdf`.

**Alternatives considered**:
- Keep pdftotext as a fallback — no current use case, dead code, perpetuates the system dependency

**Rationale**: The pluggable behaviour means a user can always configure a custom extractor. Shipping dead code invites confusion.

### Decision 4: Fix PdfProcessor.Standard — preserve blank lines in body

**Chosen**: After extracting the title (first non-blank line), keep blank lines in the remaining body. Filter only page-number lines and word-count lines from non-blank lines; blank lines pass through as paragraph separators.

**Rationale**: The current `Enum.reject(lines, &blank_line?/1)` discards all structure before any other processing. The fix is a one-line change to the body pipeline. Both extractors benefit.

## Risks / Trade-offs

- **pymupdf not installed** → `scrapper pdf-extract` fails with a clear error; the extractor returns `{:error, reason}` which surfaces in the UI as an existing extraction-failure message. Mitigation: document the dependency in scrapper README.
- **Font flag heuristics vary by PDF renderer** → Some PDFs encode italic via font name ("TimesNewRomanPS-ItalicMT") rather than flags. The script should check both `span["flags"] & 2` and font name containing "italic" or "oblique" (case-insensitive). Bold: `flags & 16` plus font name containing "bold".
- **Paragraph over-splitting** → pymupdf blocks sometimes split what should be a single paragraph across multiple blocks at page boundaries. Mitigation: within a page, consecutive same-font blocks with no large vertical gap can be merged. Leave this as a future optimisation — not in scope for this change.

## Migration Plan

1. `mix deps.get` / `uv sync` picks up new dependency (pymupdf)
2. Deploy — no DB migration needed
3. Rollback: revert config to `PdfExtractor.Pdftotext` and reinstall pdftotext; no data loss (chapters already imported are unaffected)

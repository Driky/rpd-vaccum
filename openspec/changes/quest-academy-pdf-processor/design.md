## Context

The Quest Academy series uses the default `HtmlAware` PDF processor, which extracts text from `pdftohtml` HTML output. In chapters 30–40 (old format), pdftohtml wraps the title in `<b>...</b>`. In chapters 61+ (new format), no `<b>` tag is present for the title — it is plain text on the first line, followed immediately by `<br/>`.

`HtmlAware.preprocess_html/1` deletes `<br/>` tags (replaces with `""`). When no `<b>` tag exists, the fallback `split_title_plain_text/1` strips all tags and splits on `\n`. But with `<br/>` gone, there are no `\n` line boundaries, so the first "line" becomes the title plus the entire first paragraph concatenated — easily 300+ characters, crashing the DB insert on the `varchar(255)` title column.

The fix is straightforward: replace `<br/>` with `"\n"` instead of `""`. Rather than patching `HtmlAware` and risking regressions for other series, we introduce a dedicated `QuestAcademy` processor.

## Goals / Non-Goals

**Goals:**
- Fix the DB crash for Quest Academy chapters 61+
- Support both the old (`<b>` title) and new (plain-text title) PDF formats
- Keep the processor small and focused — no over-engineering
- Wire the processor to the quest-academy series record

**Non-Goals:**
- Changing `HtmlAware` or `Standard` processors
- TSV-based paragraph detection (Quest Academy HTML has clear enough paragraph structure without it)
- Stripping or reformatting the word-count suffix in titles

## Decisions

### Decision: New module, not a patch to HtmlAware

**Choice**: `RpdReader.PdfProcessor.QuestAcademy` as a new file, not a flag or subclass of `HtmlAware`.

**Rationale**: The per-series `pdf_processor` override exists precisely for this. Patching `HtmlAware` to "replace `<br/>` with `\n` when no `<b>` title is found" would be a subtle conditional that risks breaking other series using `HtmlAware`. A dedicated module is easier to test, easier to evolve, and isolates all Quest Academy quirks in one place.

### Decision: Paragraph detection from HTML blank lines, not TSV

**Choice**: After replacing `<br/>` with `\n`, use blank lines (double `\n`) as paragraph separators instead of TSV bounding-box gap analysis.

**Rationale**: The `pdftohtml` output for Quest Academy chapters shows a consistent structure: a line ending with `<br/>\n` that continues the same paragraph, and a blank line separating distinct paragraphs. This is simpler and more robust than TSV processing for this series. TSV adds complexity and a second extractor pass that isn't needed here.

### Decision: Wire via migration, not config

**Choice**: Set `pdf_processor = "RpdReader.PdfProcessor.QuestAcademy"` on the `quest-academy` series row via an Ecto migration (data migration in the `up/0`).

**Rationale**: The `series.pdf_processor` column already exists for per-series overrides. A migration is the canonical way to change persistent data in this project. It is reproducible and tracked in version control.

### Decision: Extractor stays as Pdftohtml

**Choice**: `QuestAcademy` processor consumes `%{html: String.t(), tsv: String.t()}` from `PdfExtractor.Pdftohtml` (same extractor as `HtmlAware`).

**Rationale**: The HTML output from `pdftohtml` contains all the structural information needed (bold, italic, paragraph gaps). Switching extractors is unnecessary scope.

## Risks / Trade-offs

- **Risk**: Future Quest Academy PDFs change format again (e.g., body starts using `<b>` for non-title content). → **Mitigation**: The processor is dedicated and can be updated without affecting other series. The title extraction prioritises `<b>` only when it is short enough to be plausibly a title (implicit via the series-specific nature).

- **Trade-off**: Blank-line paragraph detection is simpler than TSV gap analysis but will miss subtle paragraph breaks if `pdftohtml` doesn't insert a blank line (e.g., very tight leading). Acceptable for Quest Academy's current output; can be revisited if needed.

## Migration Plan

1. Deploy the new `QuestAcademy` module (no breaking change, nothing wired yet)
2. Run the Ecto migration — sets `pdf_processor` on the quest-academy series row
3. Re-upload Chapter 61 via the admin PDF import UI to verify the fix

Rollback: set `pdf_processor = NULL` on the quest-academy series row to revert to `HtmlAware`.

## Open Questions

None.

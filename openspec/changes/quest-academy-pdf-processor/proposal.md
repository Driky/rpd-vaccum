## Why

Importing PDF chapters for the Quest Academy series fails for chapters 61+ with a DB crash (`value too long for type character varying(255)`). The default `HtmlAware` processor deletes `<br/>` tags instead of converting them to newlines, so when no `<b>` title tag is present (as in the newer PDF format), the fallback title extractor concatenates the title with the entire first paragraph into a single "line", exceeding the 255-char column limit. A series-specific processor isolates fixes and future tuning to Quest Academy without risking regressions in other series.

## What Changes

- **New capability**: `RpdReader.PdfProcessor.QuestAcademy` — a `PdfProcessor` implementation tailored to Quest Academy's `pdftohtml` HTML output.
- The `quest-academy` series record's `pdf_processor` field is set to `"RpdReader.PdfProcessor.QuestAcademy"` via a migration.
- No changes to `HtmlAware`, `Standard`, or any other existing processor.

## Capabilities

### New Capabilities

- `quest-academy-pdf-processor`: Processes `pdftohtml` HTML output for Quest Academy chapters. Handles both the old format (title in `<b>` tag) and the new format (plain-text title, no bold). Key fix: replaces `<br/>` with `\n` so line boundaries are preserved before title/body splitting.

### Modified Capabilities

- `pdf-import`: The per-series `pdf_processor` override requirement already exists. The migration that sets `pdf_processor` on the quest-academy series row is a data change, not a spec change.

## Impact

- **New file**: `lib/rpd_reader/pdf_processor/quest_academy.ex`
- **New test file**: `test/rpd_reader/pdf_processor/quest_academy_test.exs`
- **New migration**: sets `pdf_processor = "RpdReader.PdfProcessor.QuestAcademy"` on the `quest-academy` series row
- No changes to existing processor modules or the `pdf-import` spec behaviour

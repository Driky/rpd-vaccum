## Why

PDF chapters are imported as a single wall of text with no paragraph breaks and no inline formatting (italic, bold), because `pdftotext` is a plain-text extractor and the processor strips all blank lines. This makes imported chapters unreadable compared to the source PDF.

## What Changes

- **REMOVE** `PdfExtractor.Pdftotext` module, its test, and the `pdftotext` system dependency
- **ADD** `scrapper pdf-extract` CLI command (Python, uses `pymupdf`) that outputs markdown with `*italic*` and `**bold**` markers and blank lines between paragraphs
- **ADD** `pymupdf` as a scrapper dependency
- **ADD** `PdfExtractor.Pymupdf` in the reader — calls `scrapper pdf-extract` using the same executable resolution as `ScrapperLive`
- **FIX** `PdfProcessor.Standard` — preserve blank lines as paragraph separators instead of stripping them before processing

## Capabilities

### New Capabilities

_(none — this change improves an existing capability)_

### Modified Capabilities

- `pdf-import`: extractor is replaced (pdftotext → pymupdf); new requirements for paragraph preservation and italic/bold formatting in extracted content

## Impact

- **scrapper/**: new `pymupdf` dependency; new `pdf-extract` command
- **reader/**: `PdfExtractor.Pdftotext` deleted; `PdfExtractor.Pymupdf` added; `PdfProcessor.Standard` logic changed; config updated to point at new extractor
- **System dependency**: `pdftotext` (poppler-utils) no longer required at runtime

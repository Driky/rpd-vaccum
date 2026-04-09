## REMOVED Requirements

### Requirement: PdfExtractor is a pluggable behaviour — Pdftotext implementation
**Reason**: `pdftotext` is a plain-text extractor that cannot preserve font metadata (italic, bold). Replaced by the Pymupdf implementation.
**Migration**: Update config to `config :rpd_reader, :pdf_extractor, RpdReader.PdfExtractor.Pymupdf`. Remove `pdftotext` (poppler-utils) from system dependencies.

## ADDED Requirements

### Requirement: PdfExtractor.Pymupdf extracts formatted text via scrapper
The system SHALL provide `RpdReader.PdfExtractor.Pymupdf` as the default `pdf_extractor`. It SHALL invoke `scrapper pdf-extract <path>` using the same executable resolution as `ScrapperLive` (try `scrapper` on PATH, fall back to `uv run scrapper`), capture stdout, and return `{:ok, raw_text}`.

#### Scenario: Successful extraction returns markdown text
- **WHEN** `PdfExtractor.Pymupdf.extract/1` is called with a valid PDF path
- **THEN** it returns `{:ok, text}` where `text` contains the PDF content with `*italic*` and `**bold**` markers and blank lines between paragraphs

#### Scenario: Command failure returns error
- **WHEN** the `scrapper pdf-extract` command exits with a non-zero status
- **THEN** `extract/1` returns `{:error, reason}`

#### Scenario: Executable not found returns error
- **WHEN** neither `scrapper` nor `uv` is found in PATH
- **THEN** `extract/1` returns `{:error, reason}`

### Requirement: scrapper pdf-extract command extracts formatted text from a PDF
The scrapper CLI SHALL provide a `pdf-extract` command that accepts a PDF file path, uses `pymupdf` to extract text with font metadata, and prints to stdout: blank lines between paragraph blocks, `*text*` for italic spans, `**text**` for bold spans, and plain text for all other spans.

#### Scenario: Italic span wrapped in asterisks
- **WHEN** a PDF span has the italic font flag set (or italic in the font name)
- **THEN** the extracted text wraps that span as `*<text>*`

#### Scenario: Bold span wrapped in double asterisks
- **WHEN** a PDF span has the bold font flag set (or bold in the font name)
- **THEN** the extracted text wraps that span as `**<text>**`

#### Scenario: Paragraph blocks separated by blank lines
- **WHEN** two distinct text blocks appear in the PDF
- **THEN** the output contains a blank line between them

#### Scenario: Page number blocks are omitted
- **WHEN** a block contains only a page number (digits only, optional whitespace)
- **THEN** that block is absent from the output

### Requirement: PdfProcessor.Standard preserves paragraph breaks
The system SHALL preserve blank lines from the extractor output as paragraph separators in the returned `content`. Only page-number lines and word-count lines SHALL be removed from the body; blank lines SHALL pass through.

#### Scenario: Blank lines in body become paragraph separators
- **WHEN** the raw text contains blank lines separating body paragraphs
- **THEN** the returned `content` contains those blank lines, producing proper markdown paragraph breaks

#### Scenario: Page number lines still stripped
- **WHEN** the raw text contains a lone-number line (page number) between paragraphs
- **THEN** that line is absent from the returned `content` and the surrounding paragraphs are still separated by a blank line

#### Scenario: Word count lines still stripped
- **WHEN** the raw text contains a word-count line (e.g. `1,234 words`) between paragraphs
- **THEN** that line is absent from the returned `content`

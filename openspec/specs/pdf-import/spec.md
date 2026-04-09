# Spec: PDF Import

## Purpose

Defines how PDF files are imported as chapters: the pluggable extractor and processor behaviours, per-series processor overrides, and the LiveView upload-and-confirm flow for admin users.

## Requirements

### Requirement: PdfExtractor is a pluggable behaviour
The system SHALL define a `RpdReader.PdfExtractor` behaviour with a single callback `extract(path :: String.t()) :: {:ok, String.t()} | {:error, term()}`. The active implementation SHALL be configured via `config :rpd_reader, :pdf_extractor, Module`.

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

### Requirement: PdfProcessor is a pluggable behaviour
The system SHALL define a `RpdReader.PdfProcessor` behaviour with a single callback `process(raw_text :: String.t()) :: {:ok, %{title: String.t(), content: String.t(), word_count: non_neg_integer()}} | {:error, term()}`. The default implementation SHALL be configured via `config :rpd_reader, :pdf_processor, Module`. A per-series override SHALL be supported via the `series.pdf_processor` field (nullable string; takes precedence over config when set).

#### Scenario: Standard processor extracts title and content
- **WHEN** `RpdReader.PdfProcessor.Standard.process/1` is called with raw PDF text
- **THEN** it returns `{:ok, %{title: _, content: _, word_count: _}}` where `title` is the first non-blank line and `content` is the remaining body text as markdown

#### Scenario: Standard processor strips page numbers
- **WHEN** the raw text contains lines consisting solely of a number (page numbers)
- **THEN** those lines are absent from the returned `content`

#### Scenario: Standard processor strips word count lines
- **WHEN** the raw text contains a line matching the pattern `N,NNN words` or `N words`
- **THEN** that line is absent from the returned `content`

#### Scenario: Per-series processor override
- **WHEN** a series has `pdf_processor` set to a non-nil module name string
- **THEN** the PDF import pipeline uses that module instead of the config default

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

### Requirement: PDF chapter upload through series management UI
The system SHALL allow an admin user to upload a PDF file for an existing series or volume. The upload SHALL use Phoenix LiveView `allow_upload`. After upload the system SHALL extract text, process it, and present a preview of the extracted title and word count before saving. The chapter SHALL only be saved on explicit confirmation.

#### Scenario: Successful PDF chapter import
- **WHEN** an admin uploads a valid PDF and confirms the preview
- **THEN** a chapter row is inserted with `source = "pdf"`, `content`, `content_html`, `word_count`, `title`, and the specified `global_number`

#### Scenario: Upload restricted to admin users
- **WHEN** a non-admin authenticated user accesses the series management page
- **THEN** they are redirected away (admin-only route)

#### Scenario: Extraction failure shown to user
- **WHEN** PDF extraction fails (e.g. corrupt file, pdftotext error)
- **THEN** an error message is displayed and no chapter row is created

#### Scenario: Temp file cleaned up after processing
- **WHEN** a PDF upload is processed (success or failure)
- **THEN** the temporary file on disk is deleted

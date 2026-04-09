# Spec: PDF Import

## Purpose

Defines how PDF files are imported as chapters: the pluggable extractor and processor behaviours, per-series processor overrides, and the LiveView upload-and-confirm flow for admin users.

## Requirements

### Requirement: PdfExtractor is a pluggable behaviour
The system SHALL define a `RpdReader.PdfExtractor` behaviour with a single callback `extract(path :: String.t()) :: {:ok, String.t()} | {:error, term()}`. The active implementation SHALL be configured via `config :rpd_reader, :pdf_extractor, Module`.

#### Scenario: Pdftotext implementation extracts text
- **WHEN** `RpdReader.PdfExtractor.Pdftotext.extract/1` is called with a valid PDF path
- **THEN** it returns `{:ok, raw_text}` where `raw_text` is the full text content of the PDF

#### Scenario: Extraction failure returns error
- **WHEN** `pdftotext` exits with a non-zero status or the file does not exist
- **THEN** `extract/1` returns `{:error, reason}`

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

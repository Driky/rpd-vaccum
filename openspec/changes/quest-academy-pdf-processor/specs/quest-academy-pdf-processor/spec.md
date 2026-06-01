## ADDED Requirements

### Requirement: PdfProcessor.QuestAcademy processes pdftohtml HTML output for the Quest Academy series

`RpdReader.PdfProcessor.QuestAcademy` SHALL implement the `RpdReader.PdfProcessor` behaviour.
It SHALL accept a `%{html: String.t(), tsv: String.t()}` map (as produced by `PdfExtractor.Pdftohtml`) and return `{:ok, %{title: String.t(), content: String.t(), word_count: non_neg_integer()}}` on success or `{:error, :blank_input}` when the HTML is blank.

#### Scenario: blank HTML returns error
- **WHEN** `process/1` is called with `%{html: "", tsv: ""}` or a map where `html` is whitespace-only
- **THEN** it returns `{:error, :blank_input}`

#### Scenario: non-map input returns error
- **WHEN** `process/1` is called with a plain string or any non-map value
- **THEN** it returns `{:error, :blank_input}`

### Requirement: PdfProcessor.QuestAcademy extracts the title from the first bold tag (old format)

When the preprocessed HTML contains a `<b>...</b>` element, the first such element's text content SHALL be used as the title. The title SHALL have HTML tags and leading/trailing whitespace stripped.

#### Scenario: bold title extracted from old-format chapter
- **WHEN** the HTML contains `<b>Chapter 30 (2,554 words)<br/></b>` as the first bold element
- **THEN** `process/1` returns a map where `title` is `"Chapter 30 (2,554 words)"`

#### Scenario: bold title with non-breaking spaces decoded
- **WHEN** the HTML contains `<b>Chapter&#160;40&#160;(2,132&#160;words)<br/></b>`
- **THEN** `title` is `"Chapter 40 (2,132 words)"` (non-breaking spaces normalised to regular spaces)

### Requirement: PdfProcessor.QuestAcademy extracts the title from the first plain-text line when no bold tag is present (new format)

When the preprocessed HTML contains no `<b>...</b>` element, the processor SHALL replace `<br/>` tags with newlines, strip all remaining HTML tags, and use the first non-blank line as the title. The title SHALL have leading/trailing whitespace stripped.

#### Scenario: plain-text title extracted from new-format chapter
- **WHEN** the HTML is `<a name=1></a>Chapter 61 (2,167 words)<br/>First paragraph line one<br/>\nline two<br/>`
- **THEN** `title` is `"Chapter 61 (2,167 words)"`

#### Scenario: plain-text title does not include body content
- **WHEN** the title is followed immediately by a `<br/>` and paragraph text with no blank line
- **THEN** `title` contains only the text before the first `<br/>`, not any paragraph text

### Requirement: PdfProcessor.QuestAcademy builds body content with paragraph breaks from blank lines

After extracting the title, the processor SHALL build the body by:
1. Replacing `<br/>` with `"\n"` (preserving line boundaries)
2. Converting `<i>...</i>` spans to `*...*` markdown italic
3. Converting `<b>...</b>` spans to `**...**` markdown bold
4. Stripping remaining HTML tags (anchors, hr, html/body/head tags)
5. Treating double newlines (`\n\n`) as paragraph separators
6. Joining continuation lines (single newline) within a paragraph with a single space
7. Trimming the final result

#### Scenario: paragraphs separated by blank lines in output
- **WHEN** the HTML body has two text blocks separated by a blank line
- **THEN** the returned `content` contains `\n\n` between those paragraphs

#### Scenario: soft-wrapped lines within a paragraph joined with space
- **WHEN** a paragraph spans multiple `<br/>`-terminated lines with no blank line between them
- **THEN** those lines are joined with a single space in the returned `content`

#### Scenario: italic spans converted to markdown
- **WHEN** the body contains `<i>You don't need to do this.</i>`
- **THEN** `content` contains `*You don't need to do this.*`

#### Scenario: bold body spans converted to markdown
- **WHEN** the body contains `<b>Jackal (Drone)</b>` followed by bullet items
- **THEN** `content` contains `**Jackal (Drone)**` at that position

#### Scenario: anchor tags stripped
- **WHEN** HTML contains `<a name=2></a>` page-marker anchors
- **THEN** those tags produce no output in `content`

#### Scenario: hr tags stripped
- **WHEN** HTML contains `<hr/>` page-break tags
- **THEN** those tags produce no output in `content`

### Requirement: PdfProcessor.QuestAcademy word count excludes markdown markers

The returned `word_count` SHALL count words in `content` after stripping `*` and `**` markers, matching the convention used by other processors.

#### Scenario: word count excludes asterisks
- **WHEN** `content` contains `*italic text*` and `**bold text**`
- **THEN** `word_count` counts `italic`, `text`, `bold`, `text` (4 words), not the asterisks

### Requirement: quest-academy series uses QuestAcademy processor

The `quest-academy` series row in the database SHALL have `pdf_processor` set to `"RpdReader.PdfProcessor.QuestAcademy"`. This SHALL be applied via an Ecto migration.

#### Scenario: processor override applied
- **WHEN** a PDF is imported for the `quest-academy` series
- **THEN** `PdfImporter.import/2` resolves `RpdReader.PdfProcessor.QuestAcademy` as the processor (via the per-series override path in `PdfImporter.resolve_processor/1`)

## ADDED Requirements

### Requirement: PdfExtractor.Pdftotext extracts text from a PDF using pdftotext

`RpdReader.PdfExtractor.Pdftotext` SHALL implement the `PdfExtractor` behaviour.
`extract/1` SHALL call `pdftotext <path> -` (stdout mode, preserving paragraph structure)
via `System.cmd/2`. On exit code 0 it SHALL return `{:ok, text}`. On any non-zero exit
code it SHALL return `{:error, output}`. It SHALL support an
`Application.get_env(:rpd_reader, :__pdftotext_cmd_runner__)` test hook (same pattern as
`PdfExtractor.Pymupdf`) to allow unit testing without a real PDF or system binary.

#### Scenario: extract returns text on success
- **WHEN** `pdftotext` exits 0 with non-empty stdout
- **THEN** `extract/1` returns `{:ok, text}` where `text` is the stdout output

#### Scenario: extract returns error on failure
- **WHEN** `pdftotext` exits with a non-zero code
- **THEN** `extract/1` returns `{:error, output}` where `output` is the command output

#### Scenario: extract uses cmd runner hook in tests
- **WHEN** `Application.get_env(:rpd_reader, :__pdftotext_cmd_runner__)` is set
- **THEN** `extract/1` calls that function instead of `System.cmd/2`

---

### Requirement: Workers.ImportPdfChapter imports a PDF as a chapter via Oban

`RpdReader.Scrapper.Workers.ImportPdfChapter` SHALL be an Oban worker on the `:pdf_import`
queue. Its `perform/1` callback SHALL accept job args containing:
- `"series_id"` — integer (required)
- `"global_number"` — integer (required for flat series; nil for volumed)
- `"volume_id"` — integer (required for volumed series; nil for flat)
- `"volume_number"` — integer (required for volumed series; nil for flat)
- `"pdf_path"` — string path to a temp file (required)

The worker SHALL:
1. Load the series and (if volumed) the volume from the DB
2. Call `PdfImporter.import/2` with the series and pdf_path
3. If the chapter already exists (same `global_number` or `volume_id`+`volume_number`),
   call `Catalog.update_chapter/2`; otherwise call `Catalog.create_chapter/3`
4. Log each step via `WorkerHelper.log/4` (at minimum: start, storing, done)
5. Broadcast `:completed` via `WorkerHelper.broadcast_state/2` on success
6. Broadcast `:discarded` and return `{:error, reason}` on failure
7. Delete the temp file at `pdf_path` on both success and failure (cleanup in an `after`)

#### Scenario: flat series — new chapter created
- **WHEN** args include `global_number: 35` and no chapter with that number exists
- **THEN** `Catalog.create_chapter/3` is called with `volume: nil` and `source: "pdf"`

#### Scenario: flat series — existing chapter replaced
- **WHEN** args include `global_number: 35` and a chapter with that number already exists
- **THEN** `Catalog.update_chapter/2` is called (not `create_chapter/3`)

#### Scenario: volumed series — chapter created in volume
- **WHEN** args include `volume_id` and `volume_number`
- **THEN** `Catalog.create_chapter/3` is called with the resolved `Volume` struct

#### Scenario: extraction failure broadcasts discarded
- **WHEN** `PdfImporter.import/2` returns `{:error, reason}`
- **THEN** the worker logs the error, broadcasts `:discarded`, deletes the temp file,
  and returns `{:error, reason}`

#### Scenario: temp file is always deleted
- **WHEN** the job completes (success or failure)
- **THEN** the file at `pdf_path` is deleted

---

### Requirement: HttpClient FlareSolverr backend forwards custom headers

`HttpClient.get(:flaresolverr, url, opts)` SHALL read `opts[:req_options][:headers]`
(a list of `{name, value}` tuples). When the list is non-empty, it SHALL include a
`"headers"` key in the FlareSolverr JSON payload whose value is a map of header name →
value strings. When the list is empty or absent, the `"headers"` key SHALL be omitted.

#### Scenario: custom headers included in FlareSolverr payload
- **WHEN** `opts = [req_options: [headers: [{"apikey", "tok"}]]]`
- **THEN** the FlareSolverr POST body contains `"headers": {"apikey": "tok"}`

#### Scenario: no headers — key omitted
- **WHEN** `opts = []`
- **THEN** the FlareSolverr POST body does NOT contain a `"headers"` key

---

### Requirement: PdfProcessor.HtmlAware.parse_tsv/1 handles 12-column pdftotext TSV format

`parse_tsv/1` SHALL handle the 12-column TSV format produced by `pdftotext -tsv` on poppler 0.86+, which includes a `block_num` column between `par_num` and `line_num`:

```
level  page_num  par_num  block_num  line_num  word_num  left  top  width  height  conf  text
```

`parse_tsv/1` SHALL:
- Match only rows with exactly 12 tab-separated columns where the first column is `"5"` (word-level rows); all other rows (level 1/3/4 for page/flow/line bounding boxes) SHALL be silently dropped
- Parse `top` and `height` as floats using `Float.parse` (pdftotext outputs decimal coordinates such as `95.62` and `29.25`)
- Return `[]` for any input where no valid word rows are found

#### Scenario: 12-column word rows parsed correctly
- **WHEN** TSV contains rows with 12 columns and level `"5"`
- **THEN** each row produces a `{top, height, word}` entry in the result

#### Scenario: non-word rows ignored
- **WHEN** TSV contains level `"1"`, `"3"`, or `"4"` rows (page/flow/line bounding boxes with `###PAGE###` etc.)
- **THEN** those rows are dropped and do not appear in the result

#### Scenario: float coordinates preserved
- **WHEN** `top = "95.62"` and `height = "29.25"`
- **THEN** the result contains `{95.62, 29.25, word}` (floats, not truncated integers)

---

### Requirement: PdfProcessor.HtmlAware.preprocess_html/1 strips `<br/>` and decodes all numeric HTML entities

`preprocess_html/1` SHALL, in addition to the existing steps (Bug D), also:

1. **Strip `<br/>` tags** — `pdftohtml` inserts `<br/>` after every PDF line; these SHALL be removed so they do not become `br/>` plain-text tokens in `html_to_chunks/1`.

2. **Decode all numeric HTML entities** — `pdftohtml` encodes characters such as `"` as `&#34;`, `'` as `&#39;`, `—` as `&#8212;`, etc. `preprocess_html/1` SHALL replace every `&#NNN;` entity (decimal codepoint) with its Unicode character for codepoints > 31. This step SHALL run AFTER the `&#160;` → space replacement so non-breaking spaces normalise to regular ASCII spaces.

#### Scenario: `<br/>` stripped
- **WHEN** HTML contains `word<br/>\nnext word`
- **THEN** `preprocess_html/1` output contains no `<br/>` or `<br>` tags

#### Scenario: `&#34;` decoded to double-quote
- **WHEN** HTML contains `&#34;Hello&#34;`
- **THEN** `preprocess_html/1` output contains `"Hello"` (actual double-quote characters)

#### Scenario: numeric entity decode does not affect `&#160;` normalisation
- **WHEN** HTML contains `&#160;`
- **THEN** `preprocess_html/1` output contains a plain space (not U+00A0 non-breaking space)

#### Scenario: bold span with entity-encoded quote matched by TSV
- **WHEN** HTML body contains `<b>&#34;Why aren't you listening?</b>` and TSV has `"Why`, `aren't`, `you`, `listening?` as separate words
- **THEN** the processed content contains `**"Why aren't you listening?**` (bold applied)

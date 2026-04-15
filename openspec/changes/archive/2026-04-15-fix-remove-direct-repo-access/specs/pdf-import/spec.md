## MODIFIED Requirements

### Requirement: Workers.ImportPdfChapter imports a PDF as a chapter via Oban

`RpdReader.Scrapper.Workers.ImportPdfChapter` SHALL be an Oban worker on the `:pdf_import`
queue. Its `perform/1` callback SHALL accept job args containing:
- `"series_id"` — integer (required)
- `"global_number"` — integer (required for flat series; nil for volumed)
- `"volume_id"` — integer (required for volumed series; nil for flat)
- `"volume_number"` — integer (required for volumed series; nil for flat)
- `"pdf_path"` — string path to a temp file (required)

The worker SHALL:
1. Load the series via `Catalog.get_series!/1` and (if volumed) the volume via `Catalog.get_volume_by!/2`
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

## 1. Scrapper — pymupdf extraction command

- [x] 1.1 Add `pymupdf` to `scrapper/pyproject.toml` dependencies
- [x] 1.2 Write tests for `pdf_extract` logic (italic flag, bold flag, bold-by-name, blank lines between blocks, page number blocks omitted)
- [x] 1.3 Implement `scrapper/src/scrapper/pdf_extract.py` — pymupdf extraction with italic/bold markers and block-level blank lines
- [x] 1.4 Add `pdf-extract` command to `scrapper/src/scrapper/cli.py` wired to the extractor
- [x] 1.5 Run `uv run ruff check src/` and fix any issues

## 2. Reader — PdfProcessor.Standard paragraph fix

- [x] 2.1 Write failing tests for blank-line preservation in `PdfProcessor.Standard` (paragraph separators, page numbers still stripped, word count still stripped)
- [ ] 2.2 Fix `PdfProcessor.Standard.process/1` — preserve blank lines in body, filter only noise lines
- [ ] 2.3 Run `mix precommit` and confirm all tests pass

## 3. Reader — PdfExtractor.Pymupdf

- [ ] 3.1 Write tests for `PdfExtractor.Pymupdf` (success path, non-zero exit, executable not found) using a mock command runner
- [ ] 3.2 Implement `reader/lib/rpd_reader/pdf_extractor/pymupdf.ex` — calls `scrapper pdf-extract <path>` via `scrapper_executable/0` pattern
- [ ] 3.3 Run `mix precommit` and confirm all tests pass

## 4. Reader — Remove pdftotext, update config

- [ ] 4.1 Delete `reader/lib/rpd_reader/pdf_extractor/pdftotext.ex`
- [ ] 4.2 Delete `reader/test/rpd_reader/pdf_extractor_pdftotext_test.exs`
- [ ] 4.3 Update `reader/config/config.exs` — swap `pdf_extractor` to `RpdReader.PdfExtractor.Pymupdf`
- [ ] 4.4 Run `mix precommit` and confirm everything compiles and tests pass

# PDF Word Concatenation Fix — Explore Prompt

This file is a ready-to-use `/opsx:explore` prompt for the follow-on fix to the word-concatenation issue discovered during `pdf-formatting` implementation.

---

## Prompt

```
/opsx:explore

## Context

The `pdf-formatting` change added `scrapper pdf-extract` (Python, pymupdf) to replace
`pdftotext` for PDF text extraction. The command outputs markdown with `*italic*` and
`**bold**` markers and blank lines between paragraph blocks.

During testing with a real PDF (`Chapter 30.pdf`), a **word-concatenation issue** was
observed at line boundaries within paragraph blocks. Examples from the output:

  "It echoedthroughout the darkness"
  "The implication washorrifying"
  "he wasoff to intercept"

## Root cause hypothesis

pymupdf's `get_text("dict")` returns text broken into blocks → lines → spans. Each
span's `"text"` field contains the raw characters with no trailing newline or space at
line-wrap boundaries. The current `pdf_extract.py` joins all span texts within a block
by direct concatenation (`"".join(formatted_parts)`), so when a word wraps across a
line, the last char of one line and the first char of the next are adjacent with no
space.

Key file: `scrapper/src/scrapper/pdf_extract.py` — specifically the inner loop that
assembles `formatted_parts` from all spans across all lines of a block.

## Goal of this explore session

Design a robust fix for the word-concatenation issue that:

1. Adds a space between adjacent line spans when needed (i.e. last char of previous
   line is not whitespace AND first char of next line is not whitespace).
2. Does not break italic/bold wrapping — the space should be placed *outside* the
   markers where it belongs (e.g. `*word*` + ` ` + `next` not `*word next*`).
3. Handles edge cases: empty spans, whitespace-only spans, spans that already end
   with a space or hyphen (hyphenated line-breaks should not add an extra space).
4. Keeps the existing 5 unit tests green and adds new tests for the edge cases.

## Current implementation (excerpt)

```python
# scrapper/src/scrapper/pdf_extract.py
formatted_parts: list[str] = []
for line in block["lines"]:
    for span in line["spans"]:
        formatted_parts.append(_format_span(span))

block_text = "".join(formatted_parts).strip()
```

The fix should operate at the line-joining level (between lines, not between spans
within a line — spans within the same line are already positionally correct).

## Things to investigate

1. **Does pymupdf provide positional data that could help?** Each span has `"origin"`
   (x, y) and `"bbox"` coordinates. Could we detect a line break by comparing y
   coordinates between consecutive spans, rather than using the line/span nesting?

2. **Hyphenated breaks**: Some PDFs break words with a hyphen (e.g. "some-\nthing").
   The fix should detect a trailing hyphen and strip it + join without space, producing
   "something".  How common is this in practice?

3. **Soft-hyphen vs hard-hyphen**: Unicode soft hyphen (U+00AD) is sometimes used.
   Does pymupdf expose it, or is it silently dropped?

4. **Alternative: use `get_text("text")` per block**: pymupdf's plain-text mode may
   already handle line joining. Could we use it for blocks while still detecting
   italic/bold via the `"dict"` mode? Or would that require two passes?

5. **Impact on italic/bold markers**: If a span is italic and the last char is not a
   space, the formatted text is `*word*`. The space must go after the closing `*`, not
   before it. Confirm the fix handles this correctly.

## What to produce from this explore

1. Recommended fix approach with rationale (line-level joining vs span-level vs
   alternative API usage).
2. Edge case catalogue: hyphenated breaks, trailing spaces, empty spans, mixed
   formatting at line boundaries.
3. Updated `pdf_extract.py` pseudocode or sketch.
4. New test cases to add to `scrapper/tests/test_pdf_extract.py`.
5. Assessment of whether this fix belongs in `pdf_extract.py` alone or also requires
   changes to `PdfProcessor.Standard` in the reader.
```

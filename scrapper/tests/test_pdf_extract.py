"""Tests for scrapper.pdf_extract."""

from __future__ import annotations

from unittest.mock import MagicMock, patch

from scrapper.pdf_extract import extract_text

FLAG_ITALIC = 2
FLAG_BOLD = 16


def _make_span(text: str, flags: int = 0, font: str = "Arial") -> dict:
    return {"text": text, "flags": flags, "font": font}


def _make_line(spans: list[dict], bbox: tuple = (36, 0, 540, 13)) -> dict:
    return {"spans": spans, "bbox": bbox}


def _make_block(lines: list[dict], bbox: tuple = (0, 0, 100, 20)) -> dict:
    return {"type": 0, "lines": lines, "bbox": bbox}


def _make_page(blocks: list[dict]) -> MagicMock:
    page = MagicMock()
    page.get_text.return_value = {"blocks": blocks}
    return page


def _make_doc(pages: list[MagicMock]) -> MagicMock:
    doc = MagicMock()
    doc.__len__.return_value = len(pages)
    doc.__iter__ = MagicMock(return_value=iter(pages))
    doc.get_page_fonts.return_value = []
    return doc


# ── Existing tests (updated with explicit bboxes where needed) ─────────────


def test_italic_flag_wraps_in_asterisks():
    """Spans with italic flag are wrapped in *...*."""
    block = _make_block([_make_line([_make_span("hello", flags=FLAG_ITALIC)])])
    page = _make_page([block])
    doc = _make_doc([page])

    with patch("scrapper.pdf_extract.pymupdf.open", return_value=doc):
        result = extract_text("/fake/path.pdf")

    assert "*hello*" in result


def test_bold_flag_wraps_in_double_asterisks():
    """Spans with bold flag are wrapped in **...**."""
    block = _make_block([_make_line([_make_span("world", flags=FLAG_BOLD)])])
    page = _make_page([block])
    doc = _make_doc([page])

    with patch("scrapper.pdf_extract.pymupdf.open", return_value=doc):
        result = extract_text("/fake/path.pdf")

    assert "**world**" in result


def test_bold_by_font_name_wraps_in_double_asterisks():
    """Spans with 'bold' in font name are wrapped in **...**."""
    block = _make_block(
        [_make_line([_make_span("strong", flags=0, font="TimesNewRomanPS-BoldMT")])]
    )
    page = _make_page([block])
    doc = _make_doc([page])

    with patch("scrapper.pdf_extract.pymupdf.open", return_value=doc):
        result = extract_text("/fake/path.pdf")

    assert "**strong**" in result


def test_blocks_separated_by_blank_lines():
    """Blocks with a large vertical gap are separated by blank lines."""
    block1 = _make_block([_make_line([_make_span("Paragraph one.")])], bbox=(0, 0, 100, 20))
    block2 = _make_block([_make_line([_make_span("Paragraph two.")])], bbox=(0, 40, 100, 60))
    page = _make_page([block1, block2])
    doc = _make_doc([page])

    with patch("scrapper.pdf_extract.pymupdf.open", return_value=doc):
        result = extract_text("/fake/path.pdf")

    assert "Paragraph one.\n\nParagraph two." in result


def test_page_number_blocks_omitted():
    """Blocks containing only page numbers (digits) are omitted."""
    block_text = _make_block([_make_line([_make_span("Some text.")])], bbox=(0, 0, 100, 20))
    block_page_num = _make_block([_make_line([_make_span("42")])], bbox=(0, 40, 100, 60))
    page = _make_page([block_text, block_page_num])
    doc = _make_doc([page])

    with patch("scrapper.pdf_extract.pymupdf.open", return_value=doc):
        result = extract_text("/fake/path.pdf")

    assert "42" not in result
    assert "Some text." in result


# ── New tests ──────────────────────────────────────────────────────────────


def test_space_added_at_line_boundary():
    """Lines within a block get a space inserted when neither side has whitespace."""
    block = _make_block([
        _make_line([_make_span("shadows to")]),
        _make_line([_make_span("ambush")]),
    ])
    page = _make_page([block])
    doc = _make_doc([page])

    with patch("scrapper.pdf_extract.pymupdf.open", return_value=doc):
        result = extract_text("/fake/path.pdf")

    assert "shadows to ambush" in result
    assert "toambush" not in result


def test_no_double_space_when_line_ends_with_space():
    """No extra space is inserted when a line already ends with whitespace."""
    block = _make_block([
        _make_line([_make_span("end with space ")]),
        _make_line([_make_span("next")]),
    ])
    page = _make_page([block])
    doc = _make_doc([page])

    with patch("scrapper.pdf_extract.pymupdf.open", return_value=doc):
        result = extract_text("/fake/path.pdf")

    assert "end with space next" in result
    assert "space  next" not in result


def test_blocks_merged_when_gap_is_small():
    """Consecutive blocks with a small vertical gap are merged into one paragraph."""
    block1 = _make_block([_make_line([_make_span("First part,")])], bbox=(0, 0, 100, 20))
    block2 = _make_block([_make_line([_make_span("second part.")])], bbox=(0, 22, 100, 42))
    page = _make_page([block1, block2])
    doc = _make_doc([page])

    with patch("scrapper.pdf_extract.pymupdf.open", return_value=doc):
        result = extract_text("/fake/path.pdf")

    assert "First part, second part." in result
    assert "\n\n" not in result


def test_consecutive_bold_spans_merged():
    """Adjacent bold spans on the same line are merged into one **...** run."""
    block = _make_block([
        _make_line([
            _make_span("Ja", flags=FLAG_BOLD),
            _make_span("ckal", flags=FLAG_BOLD),
            _make_span(" (Drone)", flags=0),
        ])
    ])
    page = _make_page([block])
    doc = _make_doc([page])

    with patch("scrapper.pdf_extract.pymupdf.open", return_value=doc):
        result = extract_text("/fake/path.pdf")

    assert "**Jackal**" in result
    # Should not produce fragmented markers
    assert "**Ja****ckal**" not in result


def test_bold_via_font_descriptor():
    """Type3 fonts with FontWeight 700 in the FontDescriptor are detected as bold."""
    font_xref = 13
    fd_xref = 148
    font_obj = f"<<\n  /Type /Font\n  /Subtype /Type3\n  /FontDescriptor {fd_xref} 0 R\n>>"
    fd_obj = "<<\n  /FontWeight 700\n  /FontName /CAAAAA+.SFNS-Bold\n  /ItalicAngle 0\n>>"

    block = _make_block(
        [_make_line([_make_span("Bold text", flags=0, font=f"Type3 ({font_xref} 0 R)")])]
    )
    page = _make_page([block])

    def xref_fn(xref):
        return {font_xref: font_obj, fd_xref: fd_obj}.get(xref, "<<\n>>")

    doc = MagicMock()
    doc.__len__.return_value = 1
    doc.__iter__ = MagicMock(return_value=iter([page]))
    doc.get_page_fonts.return_value = [(font_xref, "n/a", "Type3", "", "F13", "")]
    doc.xref_object = MagicMock(side_effect=xref_fn)

    with patch("scrapper.pdf_extract.pymupdf.open", return_value=doc):
        result = extract_text("/fake/path.pdf")

    assert "**Bold text**" in result


def test_narrow_block_lines_use_newline():
    """Lines in a narrow block (stats-like) are separated by newline, not space."""
    # Wide block establishes column_right ≈ 540
    wide_block = _make_block(
        [_make_line([_make_span("Regular text fills the column.")])],
        bbox=(36, 200, 540, 215),
    )
    # Narrow stats block: line right ≈ 180, ratio = 180/540 = 33% < 70%
    stats_block = _make_block(
        [
            _make_line([_make_span("Strength: 14.5")], bbox=(58, 0, 180, 13)),
            _make_line([_make_span("Endurance: 16.0")], bbox=(58, 14, 180, 27)),
        ],
        bbox=(58, 0, 180, 30),
    )
    page = _make_page([wide_block, stats_block])
    doc = _make_doc([page])

    with patch("scrapper.pdf_extract.pymupdf.open", return_value=doc):
        result = extract_text("/fake/path.pdf")

    assert "Strength: 14.5\nEndurance: 16.0" in result
    assert "Strength: 14.5 Endurance" not in result


def test_indented_block_starts_new_paragraph():
    """A block with left margin > 45 always starts a new paragraph, even with a small gap."""
    regular_block = _make_block(
        [_make_line([_make_span("Story text.")])],
        bbox=(36, 0, 540, 13),
    )
    # Gap = 15 - 13 = 2 pt < threshold, but left=58 > 45 → new paragraph
    indented_block = _make_block(
        [_make_line([_make_span("Stats header.")])],
        bbox=(58, 15, 360, 28),
    )
    page = _make_page([regular_block, indented_block])
    doc = _make_doc([page])

    with patch("scrapper.pdf_extract.pymupdf.open", return_value=doc):
        result = extract_text("/fake/path.pdf")

    assert "\n\nStats header." in result


def test_blocks_sorted_by_y_position():
    """Blocks listed out of order in the PDF stream are sorted by y-coordinate."""
    # In the PDF stream: late_in_stream (y=600) appears before early_in_stream (y=10)
    late_in_stream = _make_block(
        [_make_line([_make_span("Late text.")])],
        bbox=(36, 600, 540, 614),
    )
    early_in_stream = _make_block(
        [_make_line([_make_span("Early text.")])],
        bbox=(36, 10, 540, 24),
    )
    page = _make_page([late_in_stream, early_in_stream])
    doc = _make_doc([page])

    with patch("scrapper.pdf_extract.pymupdf.open", return_value=doc):
        result = extract_text("/fake/path.pdf")

    early_pos = result.index("Early text.")
    late_pos = result.index("Late text.")
    assert early_pos < late_pos

"""Tests for scrapper.pdf_extract."""

from __future__ import annotations

from unittest.mock import MagicMock, patch

from scrapper.pdf_extract import extract_text

FLAG_ITALIC = 2
FLAG_BOLD = 16


def _make_span(text: str, flags: int = 0, font: str = "Arial") -> dict:
    return {"text": text, "flags": flags, "font": font}


def _make_line(spans: list[dict]) -> dict:
    return {"spans": spans}


def _make_block(lines: list[dict]) -> dict:
    return {"type": 0, "lines": lines}


def _make_page(blocks: list[dict]) -> MagicMock:
    page = MagicMock()
    page.get_text.return_value = {"blocks": blocks}
    return page


def _make_doc(pages: list[MagicMock]) -> MagicMock:
    doc = MagicMock()
    doc.__iter__ = MagicMock(return_value=iter(pages))
    return doc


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
    """Distinct text blocks are separated by blank lines."""
    block1 = _make_block([_make_line([_make_span("Paragraph one.")])])
    block2 = _make_block([_make_line([_make_span("Paragraph two.")])])
    page = _make_page([block1, block2])
    doc = _make_doc([page])

    with patch("scrapper.pdf_extract.pymupdf.open", return_value=doc):
        result = extract_text("/fake/path.pdf")

    assert "Paragraph one.\n\nParagraph two." in result


def test_page_number_blocks_omitted():
    """Blocks containing only page numbers (digits) are omitted."""
    block_text = _make_block([_make_line([_make_span("Some text.")])])
    block_page_num = _make_block([_make_line([_make_span("42")])])
    page = _make_page([block_text, block_page_num])
    doc = _make_doc([page])

    with patch("scrapper.pdf_extract.pymupdf.open", return_value=doc):
        result = extract_text("/fake/path.pdf")

    assert "42" not in result
    assert "Some text." in result

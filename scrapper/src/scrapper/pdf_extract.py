"""PDF text extraction using pymupdf with italic/bold markers."""

from __future__ import annotations

import re

import pymupdf

_FLAG_ITALIC = 2
_FLAG_BOLD = 16


def _is_italic(span: dict) -> bool:
    if span["flags"] & _FLAG_ITALIC:
        return True
    font = span.get("font", "").lower()
    return "italic" in font or "oblique" in font


def _is_bold(span: dict) -> bool:
    if span["flags"] & _FLAG_BOLD:
        return True
    font = span.get("font", "").lower()
    return "bold" in font


def _format_span(span: dict) -> str:
    text = span["text"]
    if not text.strip():
        return text
    if _is_italic(span):
        return f"*{text}*"
    if _is_bold(span):
        return f"**{text}**"
    return text


def _is_page_number_block(text: str) -> bool:
    """Return True if the block contains only digits (optional whitespace)."""
    return bool(re.fullmatch(r"\s*\d+\s*", text))


def extract_text(path: str) -> str:
    """Extract formatted text from a PDF file.

    Uses pymupdf to extract text with font metadata. Returns a string with:
    - ``*italic*`` markers for italic spans
    - ``**bold**`` markers for bold spans
    - Blank lines between paragraph blocks
    - Page-number-only blocks omitted
    """
    doc = pymupdf.open(path)
    block_texts: list[str] = []

    for page in doc:
        blocks = page.get_text("dict")["blocks"]
        for block in blocks:
            if block.get("type") != 0:
                continue

            raw_parts: list[str] = []
            for line in block["lines"]:
                for span in line["spans"]:
                    raw_parts.append(span["text"])
            raw_text = "".join(raw_parts)

            if _is_page_number_block(raw_text):
                continue

            formatted_parts: list[str] = []
            for line in block["lines"]:
                for span in line["spans"]:
                    formatted_parts.append(_format_span(span))

            block_text = "".join(formatted_parts).strip()
            if block_text:
                block_texts.append(block_text)

    return "\n\n".join(block_texts)

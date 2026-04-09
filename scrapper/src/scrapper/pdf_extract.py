"""PDF text extraction using pymupdf with italic/bold markers."""

from __future__ import annotations

import re

import pymupdf

_FLAG_ITALIC = 2
_FLAG_BOLD = 16

# Vertical gap (pts) between a block's bottom and the next block's top below
# which the two blocks are merged into the same paragraph.
# Intra-paragraph gaps in typical PDFs are ~4 pt; inter-paragraph gaps ~20 pt.
_PARAGRAPH_GAP_THRESHOLD = 10.0


def _build_font_cache(doc: pymupdf.Document) -> dict[str, tuple[bool, bool]]:
    """Return a map of span font name → (is_bold, is_italic).

    Handles Type3 embedded fonts whose ``span["flags"]`` field is always 0.
    Reads ``/FontDescriptor`` data (``/FontWeight``, ``/ItalicAngle``,
    ``/FontName``) directly from the PDF xref table.
    """
    cache: dict[str, tuple[bool, bool]] = {}
    seen: set[int] = set()

    for page_num in range(len(doc)):
        for font_info in doc.get_page_fonts(page_num):
            xref = font_info[0]
            if xref in seen:
                continue
            seen.add(xref)
            try:
                font_obj = doc.xref_object(xref)
                fd_match = re.search(r"/FontDescriptor\s+(\d+)\s+0\s+R", font_obj)
                if not fd_match:
                    continue
                fd = doc.xref_object(int(fd_match.group(1)))

                weight_m = re.search(r"/FontWeight\s+(\d+)", fd)
                if weight_m:
                    is_bold = int(weight_m.group(1)) >= 600
                else:
                    is_bold = bool(re.search(r"/FontName\s+/\S*[Bb]old", fd))

                angle_m = re.search(r"/ItalicAngle\s+(-?\d+(?:\.\d+)?)", fd)
                italic_angle = float(angle_m.group(1)) if angle_m else 0.0
                name_m = re.search(r"/FontName\s+/(\S+)", fd)
                fname = name_m.group(1).lower() if name_m else ""
                is_italic = italic_angle != 0.0 or "italic" in fname or "oblique" in fname

                # Key matches what pymupdf puts in span["font"] for Type3 fonts
                cache[f"Type3 ({xref} 0 R)"] = (is_bold, is_italic)
            except Exception:  # noqa: BLE001
                pass

    return cache


def _is_italic(span: dict, font_cache: dict[str, tuple[bool, bool]]) -> bool:
    if span["flags"] & _FLAG_ITALIC:
        return True
    font = span.get("font", "")
    if font in font_cache:
        return font_cache[font][1]
    return "italic" in font.lower() or "oblique" in font.lower()


def _is_bold(span: dict, font_cache: dict[str, tuple[bool, bool]]) -> bool:
    if span["flags"] & _FLAG_BOLD:
        return True
    font = span.get("font", "")
    if font in font_cache:
        return font_cache[font][0]
    return "bold" in font.lower()


def _apply_markers(text: str, is_bold: bool, is_italic: bool) -> str:
    """Wrap text with italic/bold markers, keeping leading/trailing whitespace outside."""
    stripped = text.strip()
    if not stripped:
        return text
    lead = text[: len(text) - len(text.lstrip())]
    trail = text[len(text.rstrip()) :]
    if is_italic:
        return f"{lead}*{stripped}*{trail}"
    if is_bold:
        return f"{lead}**{stripped}**{trail}"
    return text


def _format_line(line: dict, font_cache: dict[str, tuple[bool, bool]]) -> str:
    """Format a line's spans, merging consecutive same-style spans before wrapping."""
    groups: list[list] = []  # [text, is_bold, is_italic]
    for span in line["spans"]:
        b = _is_bold(span, font_cache)
        i = _is_italic(span, font_cache)
        if groups and groups[-1][1] == b and groups[-1][2] == i:
            groups[-1][0] += span["text"]
        else:
            groups.append([span["text"], b, i])
    return "".join(_apply_markers(g[0], g[1], g[2]) for g in groups)


def _is_page_number_block(text: str) -> bool:
    """Return True if the block contains only digits (optional whitespace)."""
    return bool(re.fullmatch(r"\s*\d+\s*", text))


def _assemble_block(block: dict, font_cache: dict[str, tuple[bool, bool]]) -> str:
    """Format all spans in a block, inserting spaces at line boundaries as needed."""
    line_texts: list[str] = []
    for line in block["lines"]:
        line_texts.append(_format_line(line, font_cache))

    result = ""
    for line_text in line_texts:
        if result and not result[-1].isspace() and line_text and not line_text[0].isspace():
            result += " "
        result += line_text

    return result.strip()


def extract_text(path: str) -> str:
    """Extract formatted text from a PDF file.

    Uses pymupdf to extract text with font metadata. Returns a string with:
    - ``*italic*`` markers for italic spans
    - ``**bold**`` markers for bold spans
    - Blank lines between paragraph blocks
    - Page-number-only blocks omitted
    - Intra-paragraph blocks (small vertical gap) merged into single paragraphs
    - Spaces inserted at line boundaries within blocks where missing
    """
    doc = pymupdf.open(path)
    font_cache = _build_font_cache(doc)

    # Collect non-empty, non-page-number blocks with their vertical extent
    raw_blocks: list[tuple[str, float, float]] = []
    for page in doc:
        for block in page.get_text("dict")["blocks"]:
            if block.get("type") != 0:
                continue
            raw_text = "".join(s["text"] for line in block["lines"] for s in line["spans"])
            if _is_page_number_block(raw_text):
                continue
            block_text = _assemble_block(block, font_cache)
            if block_text:
                raw_blocks.append((block_text, block["bbox"][1], block["bbox"][3]))

    # Group blocks into paragraphs by vertical gap
    paragraphs: list[list[str]] = []
    prev_bottom: float | None = None

    for block_text, top, bottom in raw_blocks:
        if prev_bottom is None or (top - prev_bottom) >= _PARAGRAPH_GAP_THRESHOLD:
            paragraphs.append([block_text])
        else:
            paragraphs[-1].append(block_text)
        prev_bottom = bottom

    # Join blocks within a paragraph with a space; paragraphs with a blank line
    para_strings: list[str] = []
    for para_blocks in paragraphs:
        joined = ""
        for part in para_blocks:
            if joined and not joined[-1].isspace() and part and not part[0].isspace():
                joined += " "
            joined += part
        if joined:
            para_strings.append(joined)

    return "\n\n".join(para_strings)

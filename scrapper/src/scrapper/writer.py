"""Write chapter content to markdown files on disk."""

from __future__ import annotations

from pathlib import Path


def chapter_path(out_dir: Path, chapter_number: int) -> Path:
    """Return the canonical path for a chapter file."""
    return out_dir / f"chapter-{chapter_number:04d}.md"


def chapter_exists(out_dir: Path, chapter_number: int) -> bool:
    """Return True if the chapter file already exists."""
    return chapter_path(out_dir, chapter_number).exists()


def write_chapter(out_dir: Path, chapter: dict, content: str) -> Path:
    """Write a chapter's markdown to disk. Returns the written path."""
    out_dir.mkdir(parents=True, exist_ok=True)
    path = chapter_path(out_dir, chapter["chapter_number"])
    md = f"# {chapter['title']}\n\n{content}\n"
    path.write_text(md, encoding="utf-8")
    return path

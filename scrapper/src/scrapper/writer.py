"""Write chapter content and series metadata to disk."""

from __future__ import annotations

import json
from datetime import UTC, datetime
from pathlib import Path


def chapter_path(out_dir: Path, chapter_number: int) -> Path:
    """Return the canonical path for a chapter file."""
    return out_dir / f"chapter-{chapter_number:04d}.md"


def chapter_exists(out_dir: Path, chapter_number: int) -> bool:
    """Return True if the chapter file already exists."""
    return chapter_path(out_dir, chapter_number).exists()


def write_meta(out_dir: Path, meta: dict) -> Path:
    """Write/merge series metadata to meta.json. Returns the written path.

    Merges with existing data so incremental scrapes preserve prior fields.
    Always sets last_scraped_at to the current UTC time.
    """
    path = out_dir / "meta.json"
    existing: dict = {}
    if path.exists():
        try:
            existing = json.loads(path.read_text(encoding="utf-8"))
        except (json.JSONDecodeError, OSError):
            existing = {}

    merged = {**existing, **{k: v for k, v in meta.items() if v is not None}}
    merged["last_scraped_at"] = datetime.now(UTC).isoformat()

    path.write_text(json.dumps(merged, ensure_ascii=False, indent=2), encoding="utf-8")
    return path


def write_cover(out_dir: Path, image_bytes: bytes, ext: str) -> Path:
    """Write cover image to cover.{ext}. Returns the written path."""
    path = out_dir / f"cover.{ext}"
    path.write_bytes(image_bytes)
    return path


def find_existing_series_dir(chapters_dir: Path, series_id: str) -> Path | None:
    """Return the first subdirectory of chapters_dir whose meta.json has the given series_id."""
    if not chapters_dir.is_dir():
        return None
    for d in chapters_dir.iterdir():
        if not d.is_dir():
            continue
        meta = d / "meta.json"
        if not meta.exists():
            continue
        try:
            data = json.loads(meta.read_text(encoding="utf-8"))
            if data.get("series_id") == series_id:
                return d
        except (json.JSONDecodeError, OSError):
            pass
    return None


def write_chapter(out_dir: Path, chapter: dict, content: str) -> Path:
    """Write a chapter's markdown to disk. Returns the written path."""
    out_dir.mkdir(parents=True, exist_ok=True)
    path = chapter_path(out_dir, chapter["chapter_number"])
    md = f"# {chapter['title']}\n\n{content}\n"
    path.write_text(md, encoding="utf-8")
    return path

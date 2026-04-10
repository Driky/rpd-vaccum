"""Write scrapper output to disk (cover images only)."""

from __future__ import annotations

from pathlib import Path


def write_cover(out_dir: Path, image_bytes: bytes, ext: str) -> Path:
    """Write cover image to cover.{ext}. Returns the written path."""
    path = out_dir / f"cover.{ext}"
    path.write_bytes(image_bytes)
    return path

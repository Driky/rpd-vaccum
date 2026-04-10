"""Site adapter protocol for the scrapper."""

from __future__ import annotations

from typing import Protocol, runtime_checkable


@runtime_checkable
class SiteAdapter(Protocol):
    """Protocol that every site-specific client must satisfy."""

    def get_series_meta(self, slug: str) -> dict:
        """Return metadata dict: title, synopsis, cover_url (may be None)."""
        ...

    def list_chapters(self, series_id: str) -> list[dict]:
        """Return all chapters sorted ascending by chapter_number."""
        ...

    def get_chapter_content(self, chapter_id: str) -> str:
        """Fetch chapter content and return as markdown string."""
        ...

    def download_cover(self, cover_url: str) -> tuple[bytes, str]:
        """Download cover image. Returns (image_bytes, extension)."""
        ...

    def close(self) -> None:
        """Release any held resources."""
        ...

    def __enter__(self) -> SiteAdapter:
        ...

    def __exit__(self, *args: object) -> None:
        ...

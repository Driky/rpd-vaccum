"""HTTP client for Madara-theme WordPress webnovel sites."""

from __future__ import annotations

import re

from bs4 import BeautifulSoup
from curl_cffi import requests

BASE_URL = "https://webnoveltranslations.com"
DEFAULT_HEADERS = {
    "User-Agent": (
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36"
    ),
}


def _extract_chapter_number(url: str) -> int:
    """Extract chapter number from a Madara chapter URL path.

    Handles both bare (/chapter-N/) and slug-style (/chapter-N-some-title/) URLs.
    """
    m = re.search(r"/chapter-(\d+)[^/]*/?$", url.rstrip("/"))
    if not m:
        raise ValueError(f"Cannot extract chapter number from URL: {url!r}")
    return int(m.group(1))


class MadaraClient:
    """Adapter for Madara-theme WordPress webnovel sites."""

    def __init__(self, base_url: str = BASE_URL) -> None:
        self._base_url = base_url.rstrip("/")
        self._session = requests.Session(
            impersonate="chrome",
            headers=DEFAULT_HEADERS,
            timeout=30.0,
        )

    def _url(self, path: str) -> str:
        return self._base_url + path

    def close(self) -> None:
        self._session.close()

    def __enter__(self) -> MadaraClient:
        return self

    def __exit__(self, *args: object) -> None:
        self.close()

    # ── Series ───────────────────────────────────────────────────────────────

    def get_series_meta(self, slug: str) -> dict:
        """Return metadata dict: title, synopsis, cover_url (may be None)."""
        resp = self._session.get(self._url(f"/novel/{slug}/"))
        resp.raise_for_status()
        soup = BeautifulSoup(resp.text, "html.parser")

        def og(prop: str) -> str | None:
            tag = soup.find("meta", attrs={"property": f"og:{prop}"})
            val = tag.get("content") if tag else None
            return val.strip() if val else None

        title = og("title")
        if not title:
            h1 = soup.select_one(".post-title h1")
            title = h1.get_text(strip=True) if h1 else None

        synopsis = og("description")

        cover_url: str | None = None
        img = soup.select_one(".summary_image img")
        if img:
            cover_url = img.get("src") or img.get("data-src")

        return {"title": title, "synopsis": synopsis, "cover_url": cover_url}

    def list_chapters(self, slug: str) -> list[dict]:
        """Return all chapters via AJAX endpoint, sorted ascending by chapter_number.

        POSTs to {series_url}ajax/chapters/?t=N and paginates until empty.
        """
        ajax_url = self._url(f"/novel/{slug}/ajax/chapters/")
        chapters = []
        page = 1
        while True:
            resp = self._session.post(f"{ajax_url}?t={page}")
            resp.raise_for_status()
            soup = BeautifulSoup(resp.text, "html.parser")

            items = soup.select("li.wp-manga-chapter")
            if not items:
                break

            for li in items:
                a = li.find("a")
                if not a:
                    continue
                url = a.get("href", "")
                title = a.get_text(strip=True)
                chapter_number = _extract_chapter_number(url)
                chapters.append({
                    "id": url,
                    "chapter_number": chapter_number,
                    "title": title,
                    "url": url,
                    "access_type": "FREE",
                })

            if not soup.select_one(".pagination"):
                break
            page += 1

        return sorted(chapters, key=lambda c: c["chapter_number"])

    # ── Content ──────────────────────────────────────────────────────────────

    def get_chapter_content(self, chapter_url: str) -> str:
        """Fetch chapter page and return markdown content."""
        resp = self._session.get(chapter_url)
        resp.raise_for_status()
        soup = BeautifulSoup(resp.text, "html.parser")

        container = soup.select_one(".reading-content .text-left")
        if not container:
            return ""

        parts = []
        for p in container.find_all("p"):
            text = _convert_inline(p)
            if text.strip():
                parts.append(text.strip())

        return "\n\n".join(parts)

    def download_cover(self, cover_url: str) -> tuple[bytes, str]:
        """Download a cover image. Returns (image_bytes, extension)."""
        _CT_TO_EXT = {"image/jpeg": "jpg", "image/png": "png", "image/webp": "webp"}

        resp = self._session.get(cover_url)
        resp.raise_for_status()

        ct = resp.headers.get("content-type", "").split(";")[0].strip()
        ext = _CT_TO_EXT.get(ct)
        if not ext:
            suffix = cover_url.rsplit(".", 1)[-1].lower()
            ext = suffix if suffix in {"jpg", "jpeg", "png", "webp"} else "jpg"
            if ext == "jpeg":
                ext = "jpg"

        return resp.content, ext


def _convert_inline(tag: object) -> str:
    """Convert a BeautifulSoup tag's contents to markdown, handling em/strong."""
    from bs4 import NavigableString, Tag

    parts = []
    for child in tag.children:  # type: ignore[union-attr]
        if isinstance(child, NavigableString):
            parts.append(str(child).replace("<", "&lt;").replace(">", "&gt;"))
        elif isinstance(child, Tag):
            inner = _convert_inline(child)
            if child.name == "em":
                parts.append(f"*{inner}*")
            elif child.name == "strong":
                parts.append(f"**{inner}**")
            else:
                parts.append(inner)
    return "".join(parts)

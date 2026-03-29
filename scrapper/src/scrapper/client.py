"""HTTP client for the RAPID webnovel API."""

from __future__ import annotations

import re
import time

import httpx

BASE_URL = "https://t87p34ahr7i09lm.live"
DEFAULT_HEADERS = {
    "User-Agent": (
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36"
    ),
    "Referer": BASE_URL + "/",
}
MAX_RETRIES = 3
RETRY_DELAY = 2.0
DELAY_BETWEEN_PARTS = 0.1


class RapidClient:
    """Thin wrapper around the RAPID webnovel REST and chapter API."""

    def __init__(self, base_url: str = BASE_URL) -> None:
        self._client = httpx.Client(
            base_url=base_url,
            headers=DEFAULT_HEADERS,
            timeout=30.0,
            follow_redirects=True,
        )

    def close(self) -> None:
        self._client.close()

    def __enter__(self) -> RapidClient:
        return self

    def __exit__(self, *args: object) -> None:
        self.close()

    # ── Series ───────────────────────────────────────────────────────────────

    def get_series_id(self, slug: str) -> str:
        """Resolve a series slug to its UUID.

        Tries the DB REST API first; falls back to scraping the series HTML page.
        """
        try:
            resp = self._client.get(
                "/api/db/rest/v1/series",
                params={"slug": f"eq.{slug}", "select": "id"},
            )
            resp.raise_for_status()
            data = resp.json()
            if data:
                return data[0]["id"]
        except (httpx.HTTPStatusError, httpx.RequestError, KeyError, IndexError):
            pass

        # Fallback: extract UUID from the series page HTML
        return self._extract_series_id_from_page(slug)

    def _extract_series_id_from_page(self, slug: str) -> str:
        resp = self._client.get(f"/series/{slug}")
        resp.raise_for_status()
        # Look for a UUID in the page that appears near "series_id" or as a data attribute
        pattern = r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"
        matches = re.findall(pattern, resp.text)
        if not matches:
            raise ValueError(f"Could not extract series ID for slug: {slug!r}")
        # The first UUID in the page is typically the series ID (appears in cover image URL)
        return matches[0]

    # ── Chapters ─────────────────────────────────────────────────────────────

    def list_chapters(self, series_id: str) -> list[dict]:
        """Return all chapters for a series, sorted by chapter_number."""
        resp = self._client.get(
            "/api/db/rest/v1/chapters",
            params={
                "series_id": f"eq.{series_id}",
                "select": "id,chapter_number,title,slug",
                "order": "chapter_number.asc",
                "limit": "1000",
            },
            headers={"Prefer": "count=exact"},
        )
        resp.raise_for_status()
        return resp.json()

    # ── Content ──────────────────────────────────────────────────────────────

    def get_chapter_content(self, chapter_id: str) -> str:
        """Fetch all parts of a chapter and return joined markdown."""
        token = self._get_token(chapter_id)
        part1 = self._get_part_with_retry(chapter_id, 1, token)
        total = part1["total"]
        parts = [part1["markdown"]]

        for idx in range(2, total + 1):
            time.sleep(DELAY_BETWEEN_PARTS)
            if idx % 20 == 0:
                token = self._get_token(chapter_id)
            part = self._get_part_with_retry(chapter_id, idx, token)
            parts.append(part["markdown"])

        return "\n\n".join(parts)

    def _get_token(self, chapter_id: str) -> str:
        resp = self._get_with_retry(f"/api/chapters/{chapter_id}/parts-token")
        return resp.json()["token"]

    def _get_part_with_retry(self, chapter_id: str, index: int, token: str) -> dict:
        resp = self._get_with_retry(
            f"/api/chapters/{chapter_id}/parts",
            params={"index": index, "token": token},
        )
        return resp.json()

    def _get_with_retry(self, url: str, **kwargs: object) -> httpx.Response:
        last_exc: Exception = RuntimeError("unreachable")
        for attempt in range(MAX_RETRIES):
            try:
                resp = self._client.get(url, **kwargs)  # type: ignore[arg-type]
                resp.raise_for_status()
                return resp
            except (httpx.HTTPStatusError, httpx.RequestError) as exc:
                last_exc = exc
                if attempt < MAX_RETRIES - 1:
                    time.sleep(RETRY_DELAY)
        raise last_exc

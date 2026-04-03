"""HTTP client for the RAPID webnovel API."""

from __future__ import annotations

import re
import time

from curl_cffi import requests as curl_requests
from curl_cffi.requests.exceptions import HTTPError, RequestException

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

    def __init__(self, base_url: str = BASE_URL, flaresolverr_url: str | None = None) -> None:
        self._base_url = base_url
        self._client = curl_requests.Session(
            impersonate="chrome",
            headers=DEFAULT_HEADERS,
            timeout=30.0,
        )
        if flaresolverr_url:
            self._bootstrap_cloudflare(flaresolverr_url)

    def _url(self, path: str) -> str:
        return self._base_url + path

    def _bootstrap_cloudflare(self, flaresolverr_url: str) -> None:
        """Call FlareSolverr once to get cf_clearance cookie + user-agent.

        Sets them on the underlying Session so all subsequent requests
        bypass the Cloudflare challenge.
        """
        resp = curl_requests.post(
            f"{flaresolverr_url}/v1",
            json={"cmd": "request.get", "url": BASE_URL, "maxTimeout": 120000},
            timeout=150.0,
        )
        resp.raise_for_status()
        data = resp.json()
        if data.get("status") != "ok":
            raise RuntimeError(f"FlareSolverr: {data.get('message', 'unknown error')}")
        solution = data.get("solution") or {}

        user_agent = solution.get("userAgent")
        if user_agent:
            self._client.headers["User-Agent"] = user_agent

        for cookie in solution.get("cookies", []):
            self._client.cookies.set(
                cookie["name"], cookie["value"], domain=cookie.get("domain", "")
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
                self._url("/api/db/rest/v1/series"),
                params={"slug": f"eq.{slug}", "select": "id"},
            )
            resp.raise_for_status()
            data = resp.json()
            if data:
                return data[0]["id"]
        except (HTTPError, RequestException, KeyError, IndexError):
            pass

        # Fallback: extract UUID from the series page HTML
        return self._extract_series_id_from_page(slug)

    def _extract_series_id_from_page(self, slug: str) -> str:
        resp = self._client.get(self._url(f"/series/{slug}"))
        resp.raise_for_status()
        # Look for a UUID in the page that appears near "series_id" or as a data attribute
        pattern = r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"
        matches = re.findall(pattern, resp.text)
        if not matches:
            raise ValueError(f"Could not extract series ID for slug: {slug!r}")
        # The first UUID in the page is typically the series ID (appears in cover image URL)
        return matches[0]

    def get_series_meta(self, slug: str) -> dict:
        """Return metadata dict for a series: title, synopsis, cover_url (may be None).

        Tries the REST API first (select=*), then falls back to og: meta tags from the
        series HTML page.
        """
        try:
            resp = self._client.get(
                self._url("/api/db/rest/v1/series"),
                params={"slug": f"eq.{slug}", "select": "*"},
            )
            resp.raise_for_status()
            data = resp.json()
            if data:
                row = data[0]
                title = row.get("title") or row.get("name")
                synopsis = row.get("synopsis") or row.get("description") or row.get("summary")
                cover_url = (
                    row.get("cover_url")
                    or row.get("cover")
                    or row.get("cover_image")
                    or row.get("thumbnail")
                )
                if title or synopsis or cover_url:
                    return {"title": title, "synopsis": synopsis, "cover_url": cover_url}
        except (HTTPError, RequestException, KeyError, IndexError):
            pass

        return self._scrape_series_meta(slug)

    def _scrape_series_meta(self, slug: str) -> dict:
        """Extract title, synopsis, and cover_url from og: meta tags on the series page."""
        try:
            resp = self._client.get(self._url(f"/series/{slug}"))
            resp.raise_for_status()
        except (HTTPError, RequestException):
            return {"title": None, "synopsis": None, "cover_url": None}

        html = resp.text

        def og(prop: str) -> str | None:
            m = re.search(rf'<meta[^>]+property="og:{prop}"[^>]+content="([^"]+)"', html)
            if not m:
                m = re.search(rf'<meta[^>]+content="([^"]+)"[^>]+property="og:{prop}"', html)
            return m.group(1).strip() if m else None

        title = og("title")
        if not title:
            m = re.search(r"<title>([^<]+)</title>", html)
            title = m.group(1).strip() if m else None

        return {"title": title, "synopsis": og("description"), "cover_url": og("image")}

    def download_cover(self, cover_url: str) -> tuple[bytes, str]:
        """Download a cover image. Returns (image_bytes, extension).

        Extension is derived from the Content-Type header or URL path suffix.
        """
        _CT_TO_EXT = {"image/jpeg": "jpg", "image/png": "png", "image/webp": "webp"}

        if cover_url.startswith("/"):
            cover_url = self._base_url + cover_url
        resp = self._client.get(cover_url)
        resp.raise_for_status()

        ct = resp.headers.get("content-type", "").split(";")[0].strip()
        ext = _CT_TO_EXT.get(ct)
        if not ext:
            suffix = cover_url.rsplit(".", 1)[-1].lower()
            ext = suffix if suffix in {"jpg", "jpeg", "png", "webp"} else "jpg"
            if ext == "jpeg":
                ext = "jpg"

        return resp.content, ext

    # ── Chapters ─────────────────────────────────────────────────────────────

    def list_chapters(self, series_id: str) -> list[dict]:
        """Return all chapters for a series, sorted by chapter_number."""
        resp = self._client.get(
            self._url("/api/db/rest/v1/chapters"),
            params={
                "series_id": f"eq.{series_id}",
                "select": "id,chapter_number,title,slug,access_type",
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
        resp = self._get_with_retry(self._url(f"/api/chapters/{chapter_id}/parts-token"))
        return resp.json()["token"]

    def _get_part_with_retry(self, chapter_id: str, index: int, token: str) -> dict:
        resp = self._get_with_retry(
            self._url(f"/api/chapters/{chapter_id}/parts"),
            params={"index": index, "token": token},
        )
        return resp.json()

    def _get_with_retry(self, url: str, **kwargs: object) -> curl_requests.Response:
        last_exc: Exception = RuntimeError("unreachable")
        for attempt in range(MAX_RETRIES):
            try:
                resp = self._client.get(url, **kwargs)  # type: ignore[arg-type]
                resp.raise_for_status()
                return resp
            except (HTTPError, RequestException) as exc:
                last_exc = exc
                if attempt < MAX_RETRIES - 1:
                    time.sleep(RETRY_DELAY)
        raise last_exc

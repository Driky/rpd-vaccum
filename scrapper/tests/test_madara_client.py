"""Tests for MadaraClient."""

from __future__ import annotations

from unittest.mock import MagicMock, patch

import pytest

# ---------------------------------------------------------------------------
# HTML fixtures
# ---------------------------------------------------------------------------

CHAPTERS_HTML = """
<html><body>
<ul class="version-chap">
  <li class="wp-manga-chapter">
    <a href="https://webnoveltranslations.com/novel/traigs/chapter-3/">Chapter 3: The Third</a>
  </li>
  <li class="wp-manga-chapter">
    <a href="https://webnoveltranslations.com/novel/traigs/chapter-1/">Chapter 1: The First</a>
  </li>
  <li class="wp-manga-chapter">
    <a href="https://webnoveltranslations.com/novel/traigs/chapter-2/">Chapter 2: The Second</a>
  </li>
</ul>
</body></html>
"""

CHAPTERS_HTML_NO_TRAILING_SLASH = """
<html><body>
<ul class="version-chap">
  <li class="wp-manga-chapter">
    <a href="https://webnoveltranslations.com/novel/traigs/chapter-989">Chapter 989</a>
  </li>
</ul>
</body></html>
"""


# ---------------------------------------------------------------------------
# list_chapters tests
# ---------------------------------------------------------------------------


def _make_response(html: str, status: int = 200) -> MagicMock:
    resp = MagicMock()
    resp.status_code = status
    resp.text = html
    resp.raise_for_status = MagicMock()
    return resp


def _make_client():
    from scrapper.adapters.madara import MadaraClient

    with patch("scrapper.adapters.madara.requests") as mock_requests:
        mock_session = MagicMock()
        mock_requests.Session.return_value = mock_session
        client = MadaraClient()
    return client, mock_session


class TestListChapters:
    def test_returns_list_sorted_ascending(self):
        client, session = _make_client()
        session.get.return_value = _make_response(CHAPTERS_HTML)

        chapters = client.list_chapters("traigs")

        assert [c["chapter_number"] for c in chapters] == [1, 2, 3]

    def test_chapter_has_required_fields(self):
        client, session = _make_client()
        session.get.return_value = _make_response(CHAPTERS_HTML)

        chapters = client.list_chapters("traigs")

        ch = chapters[0]
        assert ch["chapter_number"] == 1
        assert ch["title"] == "Chapter 1: The First"
        assert "traigs/chapter-1" in ch["url"]

    def test_all_chapters_are_free(self):
        client, session = _make_client()
        session.get.return_value = _make_response(CHAPTERS_HTML)

        chapters = client.list_chapters("traigs")

        assert all(c["access_type"] == "FREE" for c in chapters)

    def test_chapter_number_extracted_from_url_without_trailing_slash(self):
        client, session = _make_client()
        session.get.return_value = _make_response(CHAPTERS_HTML_NO_TRAILING_SLASH)

        chapters = client.list_chapters("traigs")

        assert chapters[0]["chapter_number"] == 989

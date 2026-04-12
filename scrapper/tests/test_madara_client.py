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

CHAPTERS_HTML_SLUG_STYLE = """
<html><body>
<ul class="version-chap">
  <li class="wp-manga-chapter">
    <a href="https://webnoveltranslations.com/novel/traigs/chapter-5-the-fifth-chapter/">Chapter 5</a>
  </li>
</ul>
</body></html>
"""

CHAPTERS_HTML_VERSION_SUFFIX = """
<html><body>
<ul class="version-chap">
  <li class="wp-manga-chapter">
    <a href="https://webnoveltranslations.com/novel/series/chapter-820v2/">Chapter 820</a>
  </li>
</ul>
</body></html>
"""

CHAPTERS_HTML_PAGINATED_PAGE1 = """
<html><body>
<ul class="version-chap">
  <li class="wp-manga-chapter">
    <a href="https://webnoveltranslations.com/novel/traigs/chapter-1/">Chapter 1</a>
  </li>
</ul>
<nav class="pagination">next</nav>
</body></html>
"""

CHAPTERS_HTML_PAGINATED_PAGE2 = """
<html><body>
<ul class="version-chap">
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


SERIES_HTML = """
<html><head>
  <meta property="og:title" content="Traigs of the Overpowered" />
  <meta property="og:description" content="A great synopsis." />
  <meta property="og:image" content="https://webnoveltranslations.com/wp-content/cover.jpg" />
</head><body>
  <div class="post-title"><h1>Traigs of the Overpowered</h1></div>
  <div class="summary_image">
    <img src="https://webnoveltranslations.com/wp-content/cover.jpg" />
  </div>
</body></html>
"""

SERIES_HTML_LAZY_COVER = """
<html><head>
  <meta property="og:title" content="Traigs of the Overpowered" />
  <meta property="og:description" content="A great synopsis." />
</head><body>
  <div class="post-title"><h1>Traigs of the Overpowered</h1></div>
  <div class="summary_image">
    <img class="img-responsive lazyload"
         src="https://webnoveltranslations.com/wp-themes/madara/images/d/lazy.png"
         data-src="https://webnoveltranslations.com/wp-content/uploads/2024/04/cover-193x278.jpg" />
  </div>
</body></html>
"""

SERIES_HTML_NO_COVER = """
<html><head>
  <meta property="og:title" content="No Cover Novel" />
  <meta property="og:description" content="A synopsis." />
</head><body>
  <div class="post-title"><h1>No Cover Novel</h1></div>
</body></html>
"""


CHAPTER_HTML = """
<html><body>
  <div class="reading-content">
    <div class="text-left">
      <p>First paragraph.</p>
      <p>Second paragraph.</p>
      <p>Third paragraph.</p>
    </div>
  </div>
</body></html>
"""

CHAPTER_HTML_WITH_MARKUP = """
<html><body>
  <div class="reading-content">
    <div class="text-left">
      <p>Normal <em>italic word</em> text.</p>
      <p>Normal <strong>bold word</strong> text.</p>
    </div>
  </div>
</body></html>
"""

CHAPTER_HTML_WITH_EMPTY_P = """
<html><body>
  <div class="reading-content">
    <div class="text-left">
      <p>Real content.</p>
      <p></p>
      <p>   </p>
      <p>More content.</p>
    </div>
  </div>
</body></html>
"""

# &lt;Gluttony&gt; in source HTML → decoded by BeautifulSoup to <Gluttony> in NavigableString
CHAPTER_HTML_WITH_ANGLE_BRACKET_NAME = """
<html><body>
  <div class="reading-content">
    <div class="text-left">
      <p>&lt;Gluttony&gt; stared at the adventurer.</p>
      <p>Normal paragraph.</p>
    </div>
  </div>
</body></html>
"""


class TestGetChapterContent:
    def test_paragraphs_joined_with_double_newline(self):
        client, session = _make_client()
        session.get.return_value = _make_response(CHAPTER_HTML)

        content = client.get_chapter_content("https://webnoveltranslations.com/novel/traigs/chapter-1/")

        assert content == "First paragraph.\n\nSecond paragraph.\n\nThird paragraph."

    def test_em_converted_to_italic_markdown(self):
        client, session = _make_client()
        session.get.return_value = _make_response(CHAPTER_HTML_WITH_MARKUP)

        content = client.get_chapter_content("https://webnoveltranslations.com/novel/traigs/chapter-1/")

        assert "*italic word*" in content

    def test_strong_converted_to_bold_markdown(self):
        client, session = _make_client()
        session.get.return_value = _make_response(CHAPTER_HTML_WITH_MARKUP)

        content = client.get_chapter_content("https://webnoveltranslations.com/novel/traigs/chapter-1/")

        assert "**bold word**" in content

    def test_empty_paragraphs_omitted(self):
        client, session = _make_client()
        session.get.return_value = _make_response(CHAPTER_HTML_WITH_EMPTY_P)

        content = client.get_chapter_content("https://webnoveltranslations.com/novel/traigs/chapter-1/")

        assert content == "Real content.\n\nMore content."


class TestConvertInlineEscaping:
    def test_angle_bracket_character_name_preserved_as_html_entity(self):
        """&lt;CharacterName&gt; in source HTML must appear as &lt;CharacterName&gt; in markdown."""
        client, session = _make_client()
        session.get.return_value = _make_response(CHAPTER_HTML_WITH_ANGLE_BRACKET_NAME)

        content = client.get_chapter_content(
            "https://webnoveltranslations.com/novel/traigs/chapter-678/"
        )

        assert "&lt;Gluttony&gt;" in content
        assert "<Gluttony>" not in content

    def test_angle_bracket_at_paragraph_start_preserved(self):
        """Character name at the start of a paragraph is also escaped."""
        client, session = _make_client()
        session.get.return_value = _make_response(CHAPTER_HTML_WITH_ANGLE_BRACKET_NAME)

        content = client.get_chapter_content(
            "https://webnoveltranslations.com/novel/traigs/chapter-678/"
        )

        # The paragraph starts with &lt;Gluttony&gt;
        first_para = content.split("\n\n")[0]
        assert first_para.startswith("&lt;Gluttony&gt;")


class TestGetSeriesMeta:
    def test_extracts_title_from_og_tag(self):
        client, session = _make_client()
        session.get.return_value = _make_response(SERIES_HTML)

        meta = client.get_series_meta("traigs")

        assert meta["title"] == "Traigs of the Overpowered"

    def test_extracts_synopsis(self):
        client, session = _make_client()
        session.get.return_value = _make_response(SERIES_HTML)

        meta = client.get_series_meta("traigs")

        assert meta["synopsis"] == "A great synopsis."

    def test_extracts_cover_url(self):
        client, session = _make_client()
        session.get.return_value = _make_response(SERIES_HTML)

        meta = client.get_series_meta("traigs")

        assert meta["cover_url"] == "https://webnoveltranslations.com/wp-content/cover.jpg"

    def test_lazy_loaded_cover_uses_data_src(self):
        client, session = _make_client()
        session.get.return_value = _make_response(SERIES_HTML_LAZY_COVER)

        meta = client.get_series_meta("traigs")

        assert meta["cover_url"] == "https://webnoveltranslations.com/wp-content/uploads/2024/04/cover-193x278.jpg"

    def test_missing_cover_returns_none(self):
        client, session = _make_client()
        session.get.return_value = _make_response(SERIES_HTML_NO_COVER)

        meta = client.get_series_meta("no-cover")

        assert meta["cover_url"] is None


class TestListChapters:
    def test_uses_post_to_ajax_endpoint(self):
        client, session = _make_client()
        session.post.return_value = _make_response(CHAPTERS_HTML)

        client.list_chapters("traigs")

        session.post.assert_called()
        call_url = session.post.call_args[0][0]
        assert "ajax/chapters/" in call_url
        assert "t=1" in call_url

    def test_returns_list_sorted_ascending(self):
        client, session = _make_client()
        session.post.return_value = _make_response(CHAPTERS_HTML)

        chapters = client.list_chapters("traigs")

        assert [c["chapter_number"] for c in chapters] == [1, 2, 3]

    def test_chapter_has_required_fields(self):
        client, session = _make_client()
        session.post.return_value = _make_response(CHAPTERS_HTML)

        chapters = client.list_chapters("traigs")

        ch = chapters[0]
        assert ch["chapter_number"] == 1
        assert ch["title"] == "Chapter 1: The First"
        assert "traigs/chapter-1" in ch["url"]

    def test_all_chapters_are_free(self):
        client, session = _make_client()
        session.post.return_value = _make_response(CHAPTERS_HTML)

        chapters = client.list_chapters("traigs")

        assert all(c["access_type"] == "FREE" for c in chapters)

    def test_chapter_number_extracted_from_url_without_trailing_slash(self):
        client, session = _make_client()
        session.post.return_value = _make_response(CHAPTERS_HTML_NO_TRAILING_SLASH)

        chapters = client.list_chapters("traigs")

        assert chapters[0]["chapter_number"] == 989

    def test_chapter_number_from_slug_style_url(self):
        client, session = _make_client()
        session.post.return_value = _make_response(CHAPTERS_HTML_SLUG_STYLE)

        chapters = client.list_chapters("traigs")

        assert chapters[0]["chapter_number"] == 5

    def test_chapter_number_from_version_suffix_url(self):
        client, session = _make_client()
        session.post.return_value = _make_response(CHAPTERS_HTML_VERSION_SUFFIX)

        chapters = client.list_chapters("series")

        assert chapters[0]["chapter_number"] == 820

    def test_pagination_fetches_next_page_until_empty(self):
        client, session = _make_client()
        session.post.side_effect = [
            _make_response(CHAPTERS_HTML_PAGINATED_PAGE1),
            _make_response(CHAPTERS_HTML_PAGINATED_PAGE2),
        ]

        chapters = client.list_chapters("traigs")

        assert session.post.call_count == 2
        assert len(chapters) == 1
        assert chapters[0]["chapter_number"] == 1

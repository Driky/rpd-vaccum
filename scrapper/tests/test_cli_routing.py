"""Tests for CLI adapter routing and --slug flag."""

from __future__ import annotations

import json
from unittest.mock import MagicMock, call, patch

from click.testing import CliRunner

from scrapper.cli import main


class TestMakeClient:
    def test_rapid_url_returns_rapid_client(self):
        from scrapper.adapters.rapid import RapidClient
        from scrapper.cli import _make_client

        with patch("scrapper.cli.RapidClient") as mock_cls:
            mock_cls.return_value = mock_cls
            client = _make_client("https://t87p34ahr7i09lm.live/series/some-slug")

        mock_cls.assert_called_once()

    def test_madara_url_returns_madara_client(self):
        from scrapper.adapters.madara import MadaraClient
        from scrapper.cli import _make_client

        with patch("scrapper.cli.MadaraClient") as mock_cls:
            mock_cls.return_value = mock_cls
            client = _make_client("https://webnoveltranslations.com/novel/some-slug/")

        mock_cls.assert_called_once()

    def test_unknown_url_falls_back_to_rapid(self):
        from scrapper.cli import _make_client

        with patch("scrapper.cli.RapidClient") as mock_cls:
            mock_cls.return_value = mock_cls
            _make_client("https://someother.site/series/slug")

        mock_cls.assert_called_once()


def _make_scrape_client_mock(slug: str = "my-series") -> MagicMock:
    """Build a mock client suitable for the scrape command."""
    client = MagicMock()
    client.__enter__ = MagicMock(return_value=client)
    client.__exit__ = MagicMock(return_value=False)
    client.get_series_meta.return_value = {"title": "My Series", "synopsis": "", "cover_url": None}
    client.list_chapters.return_value = []
    return client


class TestListCommandRouting:
    def test_list_uses_make_client_for_madara_url(self):
        """list command routes through _make_client, not hardcoded RapidClient."""
        runner = CliRunner()
        mock_client = MagicMock()
        mock_client.__enter__ = MagicMock(return_value=mock_client)
        mock_client.__exit__ = MagicMock(return_value=False)
        mock_client.list_chapters.return_value = []

        with patch("scrapper.cli._make_client", return_value=mock_client) as mock_make_client:
            runner.invoke(
                main,
                ["list", "https://webnoveltranslations.com/novel/some-slug/"],
            )

        mock_make_client.assert_called_once_with(
            "https://webnoveltranslations.com/novel/some-slug/"
        )


class TestSlugFlag:
    def _series_events(self, output: str) -> list[dict]:
        events = []
        for line in output.splitlines():
            line = line.strip()
            if not line:
                continue
            try:
                ev = json.loads(line)
                if ev.get("type") == "series":
                    events.append(ev)
            except json.JSONDecodeError:
                pass
        return events

    def test_slug_flag_overrides_series_event_slug(self):
        """JSONL series event uses --slug value, not URL-derived slug."""
        runner = CliRunner()
        mock_client = _make_scrape_client_mock()

        with patch("scrapper.cli._make_client", return_value=mock_client):
            result = runner.invoke(
                main,
                ["scrape", "https://webnoveltranslations.com/novel/traigs/", "--slug", "my-series"],
            )

        events = self._series_events(result.output)
        assert len(events) == 1
        assert events[0]["slug"] == "my-series"

    def test_without_slug_derives_from_url(self):
        """Without --slug, slug is the last URL path segment."""
        runner = CliRunner()
        mock_client = _make_scrape_client_mock()

        with patch("scrapper.cli._make_client", return_value=mock_client):
            result = runner.invoke(
                main,
                ["scrape", "https://webnoveltranslations.com/novel/traigs/"],
            )

        events = self._series_events(result.output)
        assert len(events) == 1
        assert events[0]["slug"] == "traigs"

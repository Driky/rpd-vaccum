"""Tests for CLI adapter routing and --slug flag."""

from __future__ import annotations

from unittest.mock import patch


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

"""Click CLI entry point for scrapper."""

from __future__ import annotations

import json
import sys
import time
from pathlib import Path
from urllib.parse import urlparse

import click
from rich.console import Console
from rich.table import Table

from scrapper.adapters.madara import MadaraClient
from scrapper.adapters.rapid import RapidClient
from scrapper.pdf_extract import extract_text
from scrapper.writer import write_cover

console = Console()

FLARESOLVERR_URL = __import__("os").environ.get("FLARESOLVERR_URL")

# Default output directory: ../chapters/ relative to the scrapper package root
_SCRAPPER_ROOT = Path(__file__).parent.parent.parent.parent
CHAPTERS_DIR = _SCRAPPER_ROOT / "chapters"

DELAY_CHAPTERS = 0.3

_MADARA_DOMAINS = {"webnoveltranslations.com"}


def _slug_from_url(url: str) -> str:
    """Extract the last path segment from a series URL as the slug."""
    return urlparse(url).path.rstrip("/").split("/")[-1]


def _make_client(url: str) -> RapidClient | MadaraClient:
    """Return the appropriate site adapter for the given URL."""
    domain = urlparse(url).netloc.lower().removeprefix("www.")
    if domain in _MADARA_DOMAINS:
        return MadaraClient()
    return RapidClient(flaresolverr_url=FLARESOLVERR_URL)


def _resolve_series(client: RapidClient | MadaraClient, url: str) -> tuple[str, str]:
    """Return (series_id, slug) given a series page URL.

    For RapidClient the series_id is the RAPID UUID.
    For other adapters the series_id equals the slug.
    """
    slug = _slug_from_url(url)
    if isinstance(client, RapidClient):
        series_id = client.get_series_id(slug)
    else:
        series_id = slug
    return series_id, slug


def _emit(event: dict) -> None:
    """Emit a JSONL event to stdout, flushing immediately."""
    print(json.dumps(event, ensure_ascii=False), flush=True)  # noqa: T201


def _log(message: str) -> None:
    """Emit a log JSONL event."""
    _emit({"type": "log", "message": message})


def _error(message: str) -> None:
    """Emit an error JSONL event to stdout and stderr."""
    _emit({"type": "error", "message": message})
    print(f"Error: {message}", file=sys.stderr, flush=True)  # noqa: T201


@click.group()
def main() -> None:
    """Scrapper — download chapters from RAPID webnovel."""


@main.command()
@click.argument("url")
@click.option(
    "--delay",
    default=DELAY_CHAPTERS,
    show_default=True,
    help="Delay in seconds between chapters",
)
@click.option(
    "--last",
    "last",
    default=0,
    show_default=True,
    type=int,
    help="Skip chapters with number <= this value (0 = download all)",
)
@click.option(
    "--slug",
    "slug_override",
    default=None,
    help="Override the series slug derived from the URL",
)
def scrape(url: str, delay: float, last: int, slug_override: str | None) -> None:
    """Scrape all free chapters of a series from URL, emitting JSONL to stdout."""
    if FLARESOLVERR_URL:
        _log("Solving Cloudflare challenge via FlareSolverr…")

    try:
        client_instance = _make_client(url)
    except RuntimeError as exc:
        _error(f"FlareSolverr error: {exc}")
        raise SystemExit(1) from exc

    try:
        with client_instance as client:
            series_id, url_slug = _resolve_series(client, url)
            effective_slug = slug_override or url_slug
            chapters = client.list_chapters(series_id)

            # ── Metadata + cover ──────────────────────────────────────────────
            _log("Fetching series metadata…")
            try:
                meta = client.get_series_meta(url_slug)
            except Exception as exc:  # noqa: BLE001
                _error(f"Could not fetch series metadata: {exc}")
                raise SystemExit(1) from exc

            _emit({
                "type": "series",
                "slug": effective_slug,
                "title": meta.get("title") or effective_slug,
                "synopsis": meta.get("synopsis") or "",
            })

            target = CHAPTERS_DIR / effective_slug
            target.mkdir(parents=True, exist_ok=True)

            if meta.get("cover_url"):
                try:
                    image_bytes, ext = client.download_cover(meta["cover_url"])
                    write_cover(target, image_bytes, ext)
                    _log(f"Cover saved as cover.{ext}")
                except Exception as exc:  # noqa: BLE001
                    _log(f"Could not save cover: {exc}")

            # ── Chapter filtering ─────────────────────────────────────────────
            free_chapters = [c for c in chapters if c.get("access_type", "FREE") == "FREE"]
            premium_count = len(chapters) - len(free_chapters)

            todo = [c for c in free_chapters if c["chapter_number"] > last]
            skip_count = len(free_chapters) - len(todo)

            if premium_count:
                _log(f"{premium_count} paywalled chapter(s) skipped.")

            if skip_count > 0:
                _log(f"Skipping {skip_count} chapter(s) already scraped (--last {last}).")

            if not todo:
                _log("All chapters already scraped.")
                _emit({
                    "type": "done",
                    "total": len(free_chapters),
                    "new": 0,
                    "skipped": skip_count,
                })
                return

            _log(f"{len(todo)} chapter(s) to download.")

            # ── Download ──────────────────────────────────────────────────────
            errors: list[tuple[int, str]] = []

            for chapter in todo:
                num = chapter["chapter_number"]
                title = chapter["title"]
                try:
                    content = client.get_chapter_content(chapter["id"])
                    word_count = len(content.split())
                    _emit({
                        "type": "chapter",
                        "number": num,
                        "title": title,
                        "content": content,
                        "word_count": word_count,
                    })
                    _log(f"Chapter {num} — {title} ({word_count:,} words)")
                except Exception as exc:  # noqa: BLE001
                    errors.append((num, str(exc)))
                    _log(f"Chapter {num} failed: {exc}")
                time.sleep(delay)

            new_count = len(todo) - len(errors)

            if errors:
                _log(f"{len(errors)} chapter(s) failed to download.")

            _emit({
                "type": "done",
                "total": len(free_chapters),
                "new": new_count,
                "skipped": skip_count,
            })

    except SystemExit:
        raise
    except Exception as exc:  # noqa: BLE001
        _error(str(exc))
        raise SystemExit(1) from exc


@main.command("list")
@click.argument("url")
def list_chapters(url: str) -> None:
    """List all chapters of a series without downloading."""
    with _make_client(url) as client:
        series_id, slug = _resolve_series(client, url)
        chapters = client.list_chapters(series_id)

    table = Table(title=f"Chapters — {slug}", show_header=True, header_style="bold")
    table.add_column("#", style="dim", width=6)
    table.add_column("Title")
    table.add_column("ID", style="dim")
    table.add_column("Access", width=9)

    for ch in chapters:
        access = ch.get("access_type", "?")
        style = "green" if access == "FREE" else "yellow"
        table.add_row(
            str(ch["chapter_number"]), ch["title"], ch["id"], f"[{style}]{access}[/{style}]"
        )

    console.print(table)
    console.print(f"Total: [bold]{len(chapters)}[/bold] chapters")


@main.command("pdf-extract")
@click.argument("path")
def pdf_extract(path: str) -> None:
    """Extract formatted text from a PDF file to stdout.

    Outputs text with *italic* and **bold** markers and blank lines between
    paragraph blocks.  Page-number-only blocks are omitted.
    """
    try:
        text = extract_text(path)
        click.echo(text)
    except Exception as exc:  # noqa: BLE001
        click.echo(f"Error: {exc}", err=True)
        raise SystemExit(1) from exc


if __name__ == "__main__":
    main()

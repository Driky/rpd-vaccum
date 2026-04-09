"""Click CLI entry point for scrapper."""

from __future__ import annotations

import json
import os
import sys
import time
from pathlib import Path
from urllib.parse import urlparse

import click
from rich.console import Console
from rich.progress import BarColumn, Progress, SpinnerColumn, TaskProgressColumn, TextColumn
from rich.table import Table

from scrapper.client import RapidClient
from scrapper.pdf_extract import extract_text
from scrapper.writer import (
    chapter_exists,
    find_existing_series_dir,
    write_chapter,
    write_cover,
    write_meta,
)

console = Console()

FLARESOLVERR_URL = os.environ.get("FLARESOLVERR_URL")

# Default output directory: ../chapters/ relative to the scrapper package root
_SCRAPPER_ROOT = Path(__file__).parent.parent.parent.parent
CHAPTERS_DIR = _SCRAPPER_ROOT / "chapters"

DELAY_CHAPTERS = 0.3


def _slug_from_url(url: str) -> str:
    """Extract the last path segment from a series URL as the slug."""
    return urlparse(url).path.rstrip("/").split("/")[-1]


def _find_or_default_target(
    client: RapidClient,
    chapters_dir: Path,
    series_id: str,
    slug: str,
) -> Path:
    # Pass 1: fast — check directories that already have series_id in meta.json
    found = find_existing_series_dir(chapters_dir, series_id)
    if found:
        return found

    # Pass 2: for directories without series_id, try resolving their slug via API
    if chapters_dir.is_dir():
        for d in chapters_dir.iterdir():
            if not d.is_dir() or d.name == slug:
                continue
            meta_path = d / "meta.json"
            try:
                if meta_path.exists():
                    data = json.loads(meta_path.read_text(encoding="utf-8"))
                    if data.get("series_id"):
                        continue  # already handled in pass 1
                # Treat directory name as slug and resolve
                candidate_id = client.get_series_id(d.name)
                if candidate_id == series_id:
                    return d
            except Exception:  # noqa: BLE001
                pass

    return chapters_dir / slug


def _resolve_series(client: RapidClient, url: str) -> tuple[str, str]:
    """Return (series_id, slug) given a series page URL."""
    slug = _slug_from_url(url)
    series_id = client.get_series_id(slug)
    return series_id, slug


@click.group()
def main() -> None:
    """Scrapper — download chapters from RAPID webnovel."""


@main.command()
@click.argument("url")
@click.option("--out-dir", default=None, help="Override output directory (default: ../chapters/{slug})")  # noqa: E501
@click.option(
    "--delay",
    default=DELAY_CHAPTERS,
    show_default=True,
    help="Delay in seconds between chapters",
)
def scrape(url: str, out_dir: str | None, delay: float) -> None:
    """Scrape all free chapters of a series from URL."""
    if FLARESOLVERR_URL:
        console.print("[dim]Solving Cloudflare challenge via FlareSolverr…[/dim]")

    try:
        client_instance = RapidClient(flaresolverr_url=FLARESOLVERR_URL)
    except RuntimeError as exc:
        console.print(f"[red]FlareSolverr error: {exc}[/red]")
        raise SystemExit(1) from exc

    with client_instance as client:
        series_id, slug = _resolve_series(client, url)
        chapters = client.list_chapters(series_id)

        target = (
            Path(out_dir) if out_dir
            else _find_or_default_target(client, CHAPTERS_DIR, series_id, slug)
        )
        if not out_dir and target.name != slug:
            console.print(f"[dim]Matched existing directory '{target.name}' for this series.[/dim]")
        target.mkdir(parents=True, exist_ok=True)

        # ── Metadata + cover ──────────────────────────────────────────────────
        console.print("[dim]Fetching series metadata…[/dim]")
        try:
            meta = client.get_series_meta(slug)

            last_chapter = chapters[-1]["chapter_number"] if chapters else 0
            meta_payload = {
                "series_id": series_id,
                "slug": slug,
                "title": meta.get("title"),
                "synopsis": meta.get("synopsis"),
                "cover_url": meta.get("cover_url"),
                "chapters_count": len(chapters),
                "last_chapter": last_chapter,
            }
            write_meta(target, meta_payload)

            if meta.get("cover_url"):
                image_bytes, ext = client.download_cover(meta["cover_url"])
                write_cover(target, image_bytes, ext)
                console.print(f"[dim]Cover saved as cover.{ext}[/dim]")
        except Exception as exc:  # noqa: BLE001
            console.print(f"[yellow]Could not fetch metadata: {exc}[/yellow]")

        free_chapters = [c for c in chapters if c.get("access_type", "FREE") == "FREE"]
        premium_count = len(chapters) - len(free_chapters)

        todo = [c for c in free_chapters if not chapter_exists(target, c["chapter_number"])]
        done_count = len(free_chapters) - len(todo)

        console.print(f"[bold]Series:[/bold] {slug}")
        console.print(f"[bold]Output:[/bold] {target.resolve()}")
        console.print(
            f"[green]{done_count}[/green] already downloaded, "
            f"[yellow]{len(todo)}[/yellow] remaining"
            + (f", [dim]{premium_count} paywalled[/dim]" if premium_count else "")
            + f" of {len(chapters)} total"
        )

        if not todo:
            console.print("[bold green]All chapters already downloaded.[/bold green]")
            return

        errors: list[tuple[int, str]] = []

        with Progress(
            SpinnerColumn(),
            TextColumn("[progress.description]{task.description}"),
            BarColumn(),
            TaskProgressColumn(),
            console=console,
        ) as progress:
            task = progress.add_task("Downloading...", total=len(todo))
            for chapter in todo:
                num = chapter["chapter_number"]
                title = chapter["title"]
                progress.update(task, description=f"Ch {num}: {title[:35]}")
                # Emit a plain-text line per chapter when not in a terminal
                # (e.g. when called from the reader via Port).
                if not sys.stdout.isatty():
                    sys.stdout.write(f"Ch {num}/{len(chapters)}: {title}\n")
                    sys.stdout.flush()
                try:
                    content = client.get_chapter_content(chapter["id"])
                    write_chapter(target, chapter, content)
                except Exception as exc:  # noqa: BLE001
                    errors.append((num, str(exc)))
                progress.advance(task)
                time.sleep(delay)

        if errors:
            console.print(f"\n[yellow]{len(errors)} chapter(s) failed:[/yellow]")
            for num, msg in errors[:5]:
                console.print(f"  Ch {num}: {msg}")
            if len(errors) > 5:
                console.print(f"  ... and {len(errors) - 5} more")

    console.print(f"\n[bold green]Done.[/bold green] Files in: {target.resolve()}")


@main.command("list")
@click.argument("url")
def list_chapters(url: str) -> None:
    """List all chapters of a series without downloading."""
    with RapidClient() as client:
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

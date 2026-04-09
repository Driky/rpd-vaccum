# Docker — UV for scrapper runtime — Explore Prompt

This file is a ready-to-use `/opsx:explore` prompt for switching the Docker
runtime image from a manual `pip3 install` to UV-managed dependencies.

---

## Prompt

```
/opsx:explore

## Context

The `rpd-vaccum` monorepo Dockerfile installs the scrapper's Python runtime
dependencies manually:

```dockerfile
RUN pip3 install --no-cache-dir --break-system-packages curl-cffi click rich pymupdf
```

This line has to be kept in sync with `scrapper/pyproject.toml` by hand. It
already caused one production outage: `pymupdf` was added to `pyproject.toml`
but forgotten in the Dockerfile, resulting in `ModuleNotFoundError` at runtime.

The scrapper is not pip-installed as a package. Instead, the Dockerfile copies
the source tree and uses a wrapper script:

```dockerfile
COPY --chown=rpd-reader:rpd-reader scrapper/ /app/scrapper/

RUN printf '#!/bin/sh\nPYTHONPATH=/app/scrapper/src exec python3 /app/scrapper/src/scrapper/cli.py "$@"\n' \
      > /usr/local/bin/scrapper && \
    chmod +x /usr/local/bin/scrapper
```

The reason for the wrapper (noted in a Dockerfile comment) is that `cli.py`
computes CHAPTERS_DIR using `__file__`-relative path arithmetic:

```python
_SCRAPPER_ROOT = Path(__file__).parent.parent.parent.parent  # → /app/
CHAPTERS_DIR = _SCRAPPER_ROOT / "chapters"
```

A standard `pip install` of the package would put `cli.py` in site-packages,
breaking the path resolution. The wrapper preserves the source path.

The Elixir reader resolves the scrapper binary via:

```elixir
case System.find_executable("scrapper") do
  nil ->
    uv = System.find_executable("uv") || raise "Neither 'scrapper' nor 'uv' found in PATH"
    {uv, ["run", "scrapper"]}
  path ->
    {path, []}
end
```

So the reader already supports both `scrapper` on PATH and `uv run scrapper`
as a fallback.

## Goal of this explore session

Design the switch from the manual pip line to UV-managed dependencies in the
Docker runtime image, using `uv.lock` as the single source of truth.

## Key constraint

The `__file__`-based path resolution in `cli.py` must continue to resolve
`CHAPTERS_DIR` to `/app/chapters/`. Any UV installation approach must keep
`cli.py`'s `__file__` at `/app/scrapper/src/scrapper/cli.py`.

## Approaches to evaluate

### Option A: `uv sync --frozen` (editable install) + symlink

```dockerfile
COPY --from=ghcr.io/astral-sh/uv:latest /uv /usr/local/bin/uv

WORKDIR /app/scrapper
COPY scrapper/ /app/scrapper/
RUN uv sync --frozen --no-dev
RUN ln -s /app/scrapper/.venv/bin/scrapper /usr/local/bin/scrapper
```

`uv sync` installs the local package in editable mode by default, so
`__file__` stays at `/app/scrapper/src/scrapper/cli.py`. The symlink exposes
`scrapper` on PATH so the Elixir reader finds it via `System.find_executable`.

Pros:
- `uv.lock` is the source of truth — adding a dep to `pyproject.toml` + running
  `uv lock` is sufficient; Dockerfile needs no manual update
- Pinned, reproducible installs
- Editable install preserves `__file__` path

Cons:
- Requires the UV binary in the runtime image (~10 MB static binary)
- Layer caching: `uv sync` reruns whenever `uv.lock` changes (acceptable)

### Option B: `uv export` → `pip install -r requirements.txt`

Generate a `requirements.txt` from `uv.lock` at build time, then pip-install
from it in the Docker build. The uv binary is only needed at build time.

Pros: No UV binary in the runtime image.
Cons: Requires committing or generating `requirements.txt`; two files to keep
in sync instead of one (`pyproject.toml` + `requirements.txt`).

### Option C: Keep `uv run scrapper` as the primary invocation

Drop the `scrapper` wrapper entirely. Install UV in the runtime image, keep
the scrapper source at `/app/scrapper/`, and rely on the Elixir fallback path
(`uv run scrapper`) for all invocations.

Pros: Simplest Dockerfile — no symlink, no wrapper script.
Cons: `uv run` needs to find the project (requires the working directory to be
`/app/scrapper` or a `--project` flag); the Elixir `System.cmd` call does not
set a working directory, so this may fail unless addressed.

## Questions to answer

1. Does `uv sync --frozen` install the local project in editable mode by
   default? Confirm that `__file__` in `cli.py` points to the source tree, not
   a site-packages copy.

2. For Option C: what working directory does `System.cmd/2` use in the reader?
   Is it `/app` or something else? Would `uv run --project /app/scrapper scrapper`
   work without changing the Elixir code?

3. Docker layer caching: which COPY instructions should come before `uv sync`
   to maximise cache hits? (`uv.lock` + `pyproject.toml` first, source after.)

4. Can `python3` and `python3-pip` be removed from the apt-get install once UV
   manages the venv? (UV bundles its own Python or uses a system Python?)

5. Should `poppler-utils` removal (already done) and this UV switch be bundled
   in one change or kept separate?

## What to produce from this explore

1. Recommended option with rationale.
2. Final Dockerfile snippet for the runtime stage (replace apt python3-pip line
   and the pip3 install line and the wrapper RUN block).
3. Any required changes to the Elixir `scrapper_executable/0` (likely none).
4. Layer caching strategy (order of COPY instructions).
5. Risks and open questions not listed above.
```

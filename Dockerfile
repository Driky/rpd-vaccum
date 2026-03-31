# ── Builder stage ─────────────────────────────────────────────────────────────
FROM hexpm/elixir:1.19.2-erlang-27.3.4.2-debian-bookworm-20260316-slim AS elixir-builder

RUN apt-get update -y && \
    apt-get install -y --no-install-recommends build-essential git && \
    apt-get clean && rm -rf /var/lib/apt/lists/*

WORKDIR /app

RUN mix local.hex --force && mix local.rebar --force

ENV MIX_ENV=prod

# ── Layer 1: dependencies (cached until mix.lock or config/ changes) ──────────
COPY reader/mix.exs reader/mix.lock reader/
COPY reader/config/ reader/config/

RUN cd reader && mix deps.get --only prod && mix deps.compile

# ── Layer 2: application code (cached until lib/ or priv/ changes) ───────────
COPY reader/lib/ reader/lib/
COPY reader/priv/ reader/priv/

RUN cd reader && mix compile

# ── Layer 3: assets (cached until assets/ changes) ────────────────────────────
COPY reader/assets/ reader/assets/

RUN cd reader && \
    mix tailwind.install --if-missing && \
    mix esbuild.install --if-missing && \
    mix assets.deploy

# ── Layer 4: release ──────────────────────────────────────────────────────────
RUN cd reader && mix release

# ── Runtime stage ─────────────────────────────────────────────────────────────
FROM debian:bookworm-slim AS runtime

RUN apt-get update -y && \
    apt-get install -y --no-install-recommends \
      libssl3 \
      libncurses6 \
      locales \
      python3 \
      python3-pip \
      curl \
      unzip && \
    apt-get clean && rm -rf /var/lib/apt/lists/* && \
    sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && \
    locale-gen

# Install rclone from official binary (apt ships v1.60 which predates Proton Drive support)
RUN curl -fsSL https://rclone.org/install.sh | bash

ENV LANG=en_US.UTF-8
ENV LANGUAGE=en_US:en
ENV LC_ALL=en_US.UTF-8

# Install scrapper runtime dependencies system-wide.
# --break-system-packages is required on Debian Bookworm (PEP 668).
RUN pip3 install --no-cache-dir --break-system-packages curl-cffi click rich

WORKDIR /app

# Create non-root user
RUN groupadd --gid 1001 rpd-reader && \
    useradd --uid 1001 --gid rpd-reader --no-create-home rpd-reader

# Copy Elixir release from builder
COPY --from=elixir-builder --chown=rpd-reader:rpd-reader /app/reader/_build/prod/rel/rpd_reader ./

# Copy scrapper source so cli.py is at the correct depth for its path resolver.
# cli.py computes CHAPTERS_DIR as Path(__file__).parent×4. From
# /app/scrapper/src/scrapper/cli.py that resolves to /app/ → CHAPTERS_DIR=/app/chapters/.
COPY --chown=rpd-reader:rpd-reader scrapper/ /app/scrapper/

# Wrapper that calls cli.py directly (preserves the __file__ path so path
# resolution works correctly; a pip-installed entry point would break it).
# PYTHONPATH adds the src/ directory so "from scrapper.client import ..." works.
RUN printf '#!/bin/sh\nPYTHONPATH=/app/scrapper/src exec python3 /app/scrapper/src/scrapper/cli.py "$@"\n' \
      > /usr/local/bin/scrapper && \
    chmod +x /usr/local/bin/scrapper

USER rpd-reader

# PHX_SERVER=true tells runtime.exs to start the HTTP server.
# SECRET_KEY_BASE, PHX_HOST, DATABASE_PATH must be supplied via --env-file.
ENV PHX_SERVER=true

EXPOSE 4000

CMD ["./bin/rpd_reader", "start"]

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

# curl: Coolify runs its health check inside the container with it
RUN apt-get update -y && \
    apt-get install -y --no-install-recommends \
      curl \
      libssl3 \
      libncurses6 \
      locales \
      poppler-utils && \
    apt-get clean && rm -rf /var/lib/apt/lists/* && \
    sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && \
    locale-gen

ENV LANG=en_US.UTF-8
ENV LANGUAGE=en_US:en
ENV LC_ALL=en_US.UTF-8

WORKDIR /app

# Create non-root user
RUN groupadd --gid 1001 rpd-reader && \
    useradd --uid 1001 --gid rpd-reader --no-create-home rpd-reader

# Copy Elixir release from builder
COPY --from=elixir-builder --chown=rpd-reader:rpd-reader /app/reader/_build/prod/rel/rpd_reader ./

USER rpd-reader

# PHX_SERVER=true tells runtime.exs to start the HTTP server.
# SECRET_KEY_BASE, PHX_HOST, DATABASE_URL must be provided at runtime (see deploy/HOWTO.md).
ENV PHX_SERVER=true

EXPOSE 4000

# A failed migration ends the container before it listens, so it never turns
# healthy and the previous one keeps serving. exec lets SIGTERM reach the BEAM.
CMD ["sh", "-c", "./bin/rpd_reader eval 'RpdReader.Release.migrate()' && exec ./bin/rpd_reader start"]

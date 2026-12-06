# syntax=docker/dockerfile:1.7
# Obraz serwera SZTAFETA: panel (Node) -> sz-server + sz-sim (Rust) -> debian:bookworm-slim.
# Ten sam Dockerfile buduje się dla linux/arm64 przez buildx.

# ---------- Etap 1: panel ----------
FROM node:22-bookworm-slim AS web
WORKDIR /web
COPY web/package.json web/package-lock.json ./
RUN --mount=type=cache,target=/root/.npm npm ci
COPY web/ ./
RUN npm run build

# ---------- Etap 2: Rust ----------
FROM rust:1-bookworm AS rust
# Opcjonalne certyfikaty CA (proxy/antywirus przechwytujący TLS) — zob. docker/certs/README.
COPY docker/certs/ /usr/local/share/ca-certificates/extra/
RUN update-ca-certificates
WORKDIR /src
RUN apt-get update \
    && apt-get install -y --no-install-recommends pkg-config libssl-dev libsqlite3-dev \
    && rm -rf /var/lib/apt/lists/*
# proto/ bywa wkompilowane przez build.rs albo include_str!, dlatego trafia do obrazu budującego.
COPY proto/ /src/proto/
COPY server/ /src/server/
WORKDIR /src/server
# Pamięć podręczna zależności i katalogu target (BuildKit); binaria kopiujemy poza ten katalog.
RUN --mount=type=cache,target=/usr/local/cargo/registry \
    --mount=type=cache,target=/usr/local/cargo/git \
    --mount=type=cache,target=/src/server/target \
    cargo build --release -p sz-server -p sz-sim \
    && mkdir -p /out \
    && cp target/release/sz-server target/release/sz-sim /out/

# ---------- Etap 3: obraz końcowy ----------
FROM debian:bookworm-slim
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl libsqlite3-0 \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --system --uid 10001 --home-dir /app --shell /usr/sbin/nologin sztafeta \
    && mkdir -p /app /var/lib/sztafeta /state \
    && chown sztafeta:sztafeta /var/lib/sztafeta /state

WORKDIR /app
COPY --from=rust /out/sz-server /out/sz-sim /usr/local/bin/
COPY --from=web /web/dist /app/web/dist
COPY data/ /app/data/

USER sztafeta
EXPOSE 8080 8081 8082
VOLUME ["/var/lib/sztafeta"]

HEALTHCHECK --interval=10s --timeout=3s --start-period=10s --retries=5 \
    CMD curl -fsS http://127.0.0.1:8080/v1/bootstrap >/dev/null || exit 1

ENTRYPOINT ["sz-server"]
CMD ["--listen", "0.0.0.0:8080", "--listen-dispatch", "0.0.0.0:8081", "--listen-topology", "0.0.0.0:8082", "--db", "/var/lib/sztafeta/sztafeta.db", "--data", "/app/data", "--web", "/app/web/dist"]

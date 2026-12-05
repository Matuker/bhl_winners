# Obraz deweloperski: Rust + narzędzia do testów i budowy danych na podmontowanym repo.
# Katalogi budowania (target, rejestr cargo) żyją na wolumenach nazwanych — patrz docker-compose.yml.
FROM rust:1-bookworm

ARG PMTILES_VERSION=1.22.3

# Opcjonalne certyfikaty CA (proxy/antywirus przechwytujący TLS) — zob. docker/certs/README.
COPY docker/certs/ /usr/local/share/ca-certificates/extra/
RUN update-ca-certificates

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        curl ca-certificates git jq unzip pkg-config libssl-dev libsqlite3-dev \
    && rm -rf /var/lib/apt/lists/*

# Narzędzie `pmtiles extract` do wycinania kafli (służy usłudze `data`).
RUN arch="$(uname -m)" \
    && case "$arch" in x86_64) pa=x86_64 ;; aarch64) pa=arm64 ;; *) echo "nieobsługiwana architektura: $arch" >&2; exit 1 ;; esac \
    && curl -fsSL "https://github.com/protomaps/go-pmtiles/releases/download/v${PMTILES_VERSION}/go-pmtiles_${PMTILES_VERSION}_Linux_${pa}.tar.gz" \
        | tar -xz -C /usr/local/bin pmtiles \
    && pmtiles version

ENV CARGO_TARGET_DIR=/cache/target \
    CARGO_TERM_COLOR=always
WORKDIR /work/server

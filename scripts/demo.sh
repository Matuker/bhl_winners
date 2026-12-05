#!/usr/bin/env sh
# Pełne demo bez telefonów: serwer + panel (http://localhost:8080) + symulowane telefony w pętli.
# Czysty start: docker compose down -v
set -eu
cd "$(dirname "$0")/.."
exec docker compose --profile demo up --build "$@"

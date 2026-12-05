#!/usr/bin/env sh
# Generuje kod Dart z proto/sztafeta.proto do mobile/lib/gen/ (w kontenerze).
set -eu
cd "$(dirname "$0")/.."
exec docker compose run --rm --build proto

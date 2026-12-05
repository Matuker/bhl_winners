#!/usr/bin/env sh
# Wszystkie testy w kontenerach (docs/spec/12-kontenery.md §3). Kod wyjścia != 0 przy pierwszej porażce.
# Opcjonalnie: scripts/test.sh mobile  — dodatkowo flutter analyze/test w kontenerze.
set -eu
cd "$(dirname "$0")/.."

docker compose run --rm test-rust
docker compose run --rm test-web
if [ "${1:-}" = "mobile" ]; then
  docker compose run --rm test-mobile
fi
status=0
docker compose --profile test up --build --abort-on-container-exit --exit-code-from e2e e2e server || status=$?
docker compose --profile test down
exit "$status"

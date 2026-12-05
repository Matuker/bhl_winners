#!/usr/bin/env sh
# Wszystkie testy w kontenerach (docs/spec/12-kontenery.md §3). Kod wyjścia != 0 przy pierwszej porażce.
#   scripts/test.sh          test-rust, test-web, scenariusz E2E
#   scripts/test.sh mobile   dodatkowo test-mobile (flutter analyze/test; duży obraz)
# Usługi test-* mają profil "test", więc compose run znajduje je tylko z tym profilem.
set -eu
cd "$(dirname "$0")/.."

docker compose --profile test run --rm test-rust
docker compose --profile test run --rm test-web
if [ "${1:-}" = "mobile" ]; then
  docker compose --profile test run --rm test-mobile
fi
status=0
docker compose --profile test up --build --abort-on-container-exit --exit-code-from e2e e2e server || status=$?
docker compose --profile test down
exit "$status"

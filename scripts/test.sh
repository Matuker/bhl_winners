#!/usr/bin/env sh
# Wszystkie testy w kontenerach (docs/spec/12-kontenery.md §3). Kod wyjścia != 0 przy pierwszej porażce.
#   scripts/test.sh          test-rust, test-web, scenariusz E2E z restartem serwera (14/14)
#   scripts/test.sh mobile   dodatkowo test-mobile (flutter analyze/test; duży obraz)
#   scripts/test.sh e2e      tylko scenariusz E2E z restartem serwera
# Zmienne: SZ_COMPOSE_PROJECT (projekt compose, domyślnie nazwa katalogu), SZ_E2E_PORT (port hosta serwera E2E, 18080).
# E2E działa w osobnym projekcie "<projekt>-e2e" (własna baza; porządkowanie nie dotyka cache'ów budowania).
set -eu
cd "$(dirname "$0")/.."

export MSYS_NO_PATHCONV=1 # Git Bash na Windowsie: nie zamieniaj /state/... w argumentach na ścieżki hosta
proj="${SZ_COMPOSE_PROJECT:-$(basename "$PWD" | tr 'A-Z' 'a-z')}"
dc() { docker compose -p "$proj" "$@"; }

if [ "${1:-}" != "e2e" ]; then
  dc --profile test run --rm test-rust
  dc --profile test run --rm test-web
  if [ "${1:-}" = "mobile" ]; then
    dc --profile test run --rm test-mobile
  fi
fi

# E2E: kroki 1-10 i 12-14 robi usługa e2e (--assert); krok 11 (restart) robi ten skrypt:
# zapis stanu -> restart kontenera serwera (ta sama baza) -> porównanie.
# Symulator w E2E jeździ kierowcami demo, więc serwer E2E działa bez --real-drivers-only (SZ_REAL_DRIVERS_ONLY=false).
e2e() { SZ_PORT="${SZ_E2E_PORT:-18080}" SZ_REAL_DRIVERS_ONLY=false SZ_SCENARIO=warszawa.json docker compose -p "$proj-e2e" --profile test "$@"; }
cleanup() { e2e down -v >/dev/null 2>&1 || true; }
trap cleanup EXIT
# Stan przed restartem leży na wolumenie e2e-state (bez montowania ścieżek hosta - działa też w Git Bash).
sim() { e2e run --rm e2e "$@"; }

e2e up -d --build --wait server
e2e run --rm e2e
sim check-state --server http://server:8080 --save /state/state.json
e2e restart server
e2e up -d --wait server
sim check-state --server http://server:8080 --compare /state/state.json
echo "E2E: zielone (14/14; krok 11 - restart kontenera serwera - sprawdzony: stan po restarcie identyczny)."

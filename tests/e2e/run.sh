#!/usr/bin/env bash
# Scenariusz E2E natywnie (to samo, co robi usługa `e2e` w kontenerze, plus sprawdzenie restartu):
#   serwer na bazie tymczasowej -> sz-sim scenario demo --assert -> check-state --save
#   -> restart serwera (ta sama baza) -> check-state --compare
# Kod wyjścia 0 = wszystko zielone. Zmienne: PORT (domyślnie 18080), SZ_SKIP_BUILD=1 (bez cargo build).
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"

PORT="${PORT:-18080}"
URL="http://127.0.0.1:${PORT}"
exe=""
case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) exe=".exe" ;; esac
bin="${SZ_BIN_DIR:-server/target/debug}"

if [ "${SZ_SKIP_BUILD:-0}" != "1" ]; then
  cargo build --manifest-path server/Cargo.toml -p sz-server -p sz-sim
fi

tmp="$(mktemp -d)"
db="$tmp/e2e.db"
state="$tmp/state.json"
log="$tmp/server.log"
pid=""

stop_server() {
  if [ -n "$pid" ]; then
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    pid=""
  fi
}
cleanup() {
  stop_server
  rm -rf "$tmp"
}
trap cleanup EXIT

start_server() {
  "$bin/sz-server$exe" --listen "127.0.0.1:${PORT}" --listen-dispatch 127.0.0.1:0 --listen-topology 127.0.0.1:0 --db "$db" --data data --web web/dist >>"$log" 2>&1 &
  pid=$!
}

echo "== 1/4 start serwera ($URL, baza tymczasowa $db)"
start_server

echo "== 2/4 scenariusz demo z asercjami"
if ! "$bin/sz-sim$exe" scenario demo --server "$URL" --data data --assert; then
  echo "Scenariusz NIE przeszedł. Ogon dziennika serwera:" >&2
  tail -n 30 "$log" >&2 || true
  exit 1
fi

echo "== 3/4 zapis stanu przed restartem"
"$bin/sz-sim$exe" check-state --server "$URL" --save "$state"

echo "== 4/4 restart serwera (ta sama baza) i porównanie stanu"
stop_server
start_server
"$bin/sz-sim$exe" check-state --server "$URL" --compare "$state"

echo "E2E: zielone (krok 11 sprawdzony tym skryptem: stan po restarcie identyczny)."

#!/usr/bin/env sh
# Ładuje dane wyjściowe pokazu (data/scenario/dane-demo.json) do działającego serwera:
# otwarte potrzeby, pozycje ciężarówek, utrudnienia, komunikaty, stany magazynów i ruch mesh.
#   scripts/dane.sh [--reset]      --reset najpierw przywraca czysty scenariusz (demo/reset)
# Domyślnie uruchamia seeder z obrazu Dockera (profil tools); bez Dockera: SZ_NATIVE=1 (potrzebny Rust).
# Zmienne: SZ_URL (adres serwera dla trybu natywnego, domyślnie http://localhost:8080), SZ_NATIVE=1.
# Nie tworzy zleceń i nie nadaje ról; telefony kierowców rejestruje się osobno.
set -eu
cd "$(dirname "$0")/.."

if [ "${SZ_NATIVE:-}" = "1" ]; then
  url="${SZ_URL:-http://localhost:8080}"
  exec cargo run -q --manifest-path server/Cargo.toml -p sz-sim -- seed --server "$url" --data data --file data/scenario/dane-demo.json "$@"
fi
exec docker compose --profile tools run --rm seed "$@"

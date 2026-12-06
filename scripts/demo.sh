#!/usr/bin/env sh
# Pokaz na prawdziwych telefonach: serwer + panel; zlecenia idą tylko do kierowców z nadaną rolą na telefonie.
# SZ_SIM=1: zamiast tego pełne demo bez telefonów (symulowane telefony w pętli, profil demo).
# Czeka, aż GET /v1/bootstrap zwróci 200, i wypisuje adresy. Zatrzymanie: docker compose --profile demo down
# Czysty start (kasuje dziennik): docker compose down -v
# Zmienne: SZ_PORT (port hosta sztabu, domyślnie 8080), SZ_PORT_DISPATCH (spedycja, 8081), SZ_PORT_TOPOLOGY (topologia, 8082), SZ_WAIT_S (limit oczekiwania, domyślnie 300), SZ_COMPOSE_PROJECT (nazwa projektu compose; opcjonalnie).
set -eu
cd "$(dirname "$0")/.."

port="${SZ_PORT:-8080}"
port_dispatch="${SZ_PORT_DISPATCH:-8081}"
port_topology="${SZ_PORT_TOPOLOGY:-8082}"
wait_s="${SZ_WAIT_S:-300}"

export SZ_PORT="$port" SZ_PORT_DISPATCH="$port_dispatch" SZ_PORT_TOPOLOGY="$port_topology"
if [ "${SZ_SIM:-0}" = "1" ]; then
  # Symulator gra kierowców demo, więc serwer musi przydzielać zlecenia także im.
  export SZ_REAL_DRIVERS_ONLY=false SZ_SCENARIO=warszawa.json
  docker compose ${SZ_COMPOSE_PROJECT:+-p "$SZ_COMPOSE_PROJECT"} --profile demo up --build -d "$@"
else
  docker compose ${SZ_COMPOSE_PROJECT:+-p "$SZ_COMPOSE_PROJECT"} up --build -d "$@" server
fi

url="http://localhost:${port}/v1/bootstrap"
echo "Czekam na ${url} (do ${wait_s} s)..."
i=0
code=000
while [ "$i" -lt "$wait_s" ]; do
  code=$(curl -s -o /dev/null -w '%{http_code}' "$url" 2>/dev/null || true)
  [ "$code" = "200" ] && break
  i=$((i + 1))
  sleep 1
done
if [ "$code" != "200" ]; then
  echo "Serwer nie odpowiedział 200 w ${wait_s} s (ostatni kod: ${code}). Logi: docker compose logs server" >&2
  exit 1
fi

echo
echo "Serwer działa (200)."
echo "  Sztab centralny:  http://localhost:${port}/"
echo "  Spedycja:         http://localhost:${port_dispatch}/"
echo "  Topologia:        http://localhost:${port_topology}/"
echo
echo "Adres serwera dla telefonów (ta sama sieć, zapora musi przepuszczać port ${port}; porty ${port_dispatch} i ${port_topology} tylko przy otwieraniu Spedycji i Topologii z innego komputera):"
ips=$( (hostname -I 2>/dev/null || ipconfig getifaddr en0 2>/dev/null || true) | tr ' ' '\n' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' || true)
if [ -z "$ips" ]; then
  echo "  (nie wykryto adresu IP; sprawdź ipconfig / ip addr)"
else
  for ip in $ips; do echo "  http://${ip}:${port}"; done
fi
echo
echo "Logi: docker compose logs -f   Stop: docker compose --profile demo down"

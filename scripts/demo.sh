#!/usr/bin/env sh
# Pełne demo bez telefonów: serwer + panel + symulowane telefony w pętli (profil demo).
# Czeka, aż GET /v1/bootstrap zwróci 200, i wypisuje adresy. Zatrzymanie: docker compose --profile demo down
# Czysty start (kasuje dziennik): docker compose down -v
# Zmienne: SZ_PORT (port hosta, domyślnie 8080), SZ_WAIT_S (limit oczekiwania, domyślnie 300), SZ_COMPOSE_PROJECT (nazwa projektu compose; opcjonalnie).
set -eu
cd "$(dirname "$0")/.."

port="${SZ_PORT:-8080}"
wait_s="${SZ_WAIT_S:-300}"

export SZ_PORT="$port"
docker compose ${SZ_COMPOSE_PROJECT:+-p "$SZ_COMPOSE_PROJECT"} --profile demo up --build -d "$@"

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
echo "  Sztab:      http://localhost:${port}/"
echo "  Spedytor:   http://localhost:${port}/spedytor"
echo "  Topologia:  http://localhost:${port}/topologia"
echo
echo "Adres serwera dla telefonów (ta sama sieć, zapora musi przepuszczać port ${port}):"
ips=$( (hostname -I 2>/dev/null || ipconfig getifaddr en0 2>/dev/null || true) | tr ' ' '\n' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' || true)
if [ -z "$ips" ]; then
  echo "  (nie wykryto adresu IP; sprawdź ipconfig / ip addr)"
else
  for ip in $ips; do echo "  http://${ip}:${port}"; done
fi
echo
echo "Logi: docker compose logs -f   Stop: docker compose --profile demo down"

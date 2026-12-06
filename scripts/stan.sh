#!/usr/bin/env sh
# Zapis i przywrócenie całego stanu serwera (docs/spec/11, „Stan przed testami”).
#   scripts/stan.sh zapisz [plik]      zapisuje migawkę (domyślnie data/snapshots/stan-<RRRRMMDD-GGMMSS>.json)
#   scripts/stan.sh przywroc <plik> [-y]   przywraca stan z migawki (pyta o potwierdzenie, -y pomija pytanie)
# Zmienna: SZ_URL (adres serwera, domyślnie http://localhost:8080). Wymaga curl.
set -eu
cd "$(dirname "$0")/.."

url="${SZ_URL:-http://localhost:8080}"
cmd="${1:-}"
[ -n "$cmd" ] && shift

summary() { # drukuje podsumowanie z pliku migawki (bez jq: grep po zwartym fragmencie)
  grep -o '"summary":{[^}]*}' "$1" | head -n 1 || true
}

case "$cmd" in
  zapisz)
    out="${1:-data/snapshots/stan-$(date +%Y%m%d-%H%M%S).json}"
    mkdir -p "$(dirname "$out")"
    code=$(curl -sS -o "$out" -w '%{http_code}' -H 'X-Actor: hq' "$url/api/demo/snapshot") || { rm -f "$out"; echo "Nie można połączyć się z $url" >&2; exit 1; }
    if [ "$code" != "200" ]; then
      echo "Serwer odpowiedział $code: $(cat "$out")" >&2
      rm -f "$out"
      exit 1
    fi
    echo "Zapisano migawkę: $out"
    summary "$out"
    ;;
  przywroc)
    file="${1:-}"
    [ -n "$file" ] && [ -f "$file" ] || { echo "Użycie: scripts/stan.sh przywroc <plik> [-y]" >&2; exit 2; }
    yes="no"
    [ "${2:-}" = "-y" ] && yes="yes"
    if [ "$yes" != "yes" ]; then
      echo "To zastąpi cały stan serwera $url stanem z pliku $file (zlecenia, potrzeby, stany magazynów z testów przepadną)."
      printf 'Kontynuować? [t/N] '
      read -r ans
      case "$ans" in t|T|tak|TAK|y|Y) ;; *) echo "Przerwano."; exit 1 ;; esac
    fi
    resp=$(mktemp)
    code=$(curl -sS -o "$resp" -w '%{http_code}' -X POST -H 'X-Actor: hq' -H 'Content-Type: application/json' --data-binary "@$file" "$url/api/demo/restore") || { rm -f "$resp"; echo "Nie można połączyć się z $url" >&2; exit 1; }
    cat "$resp"; echo
    rm -f "$resp"
    [ "$code" = "200" ] || { echo "Przywracanie nie powiodło się (HTTP $code)." >&2; exit 1; }
    echo "Stan przywrócony."
    ;;
  *)
    echo "Użycie: scripts/stan.sh zapisz [plik] | przywroc <plik> [-y]" >&2
    exit 2
    ;;
esac

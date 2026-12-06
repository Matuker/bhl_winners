#!/usr/bin/env bash
# Odtwarza pliki danych map jedną komendą (wymaga sieci, curl, cargo):
#   data/graph/warszawa.szg           graf drogowy (OSM przez Overpass)
#   data/tiles/warszawa.pmtiles       kafle wektorowe (Protomaps)
#   data/map-assets/**                czcionki (glify PBF) i ikony (sprite)
#
# Użycie: scripts/build-data.sh [graph] [tiles] [assets]   (bez argumentów: wszystko)
# Zmienne: BBOX, MAXZOOM, PM_BUILD (np. 20261205; domyślnie dzisiejszy, a gdy brak, wczorajszy),
#          PMTILES (ścieżka do go-pmtiles), WORK (katalog tymczasowy na pobrane narzędzia i odpowiedź Overpass).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BBOX="${BBOX:-52.185,20.94,52.275,21.09}"   # min_lat,min_lon,max_lat,max_lon
REGION_BBOX="${REGION_BBOX:-52.05,20.75,52.40,21.35}"   # podkład panelu web
MAXZOOM="${MAXZOOM:-14}"
GOPMTILES_VER="${GOPMTILES_VER:-1.31.2}"
ASSETS_REF="${ASSETS_REF:-main}"
WORK="${WORK:-${TMPDIR:-${TEMP:-/tmp}}/sztafeta-build}"
mkdir -p "$WORK"

steps=("$@")
[ ${#steps[@]} -eq 0 ] && steps=(graph tiles assets)

build_graph() {
  echo "== graf drogowy =="
  cargo run --release --quiet --manifest-path "$ROOT/server/crates/tools/Cargo.toml" -- \
    osm2graph --bbox "$BBOX" --out "$ROOT/data/graph/warszawa.szg" --cache "$WORK/overpass"
}

find_pmtiles() {
  if [ -n "${PMTILES:-}" ]; then echo "$PMTILES"; return; fi
  if command -v pmtiles >/dev/null 2>&1; then command -v pmtiles; return; fi
  local dir="$WORK/go-pmtiles-$GOPMTILES_VER" base="https://github.com/protomaps/go-pmtiles/releases/download/v$GOPMTILES_VER"
  mkdir -p "$dir"
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*)
      [ -x "$dir/pmtiles.exe" ] || { curl -sSfL -o "$dir/p.zip" "$base/go-pmtiles_${GOPMTILES_VER}_Windows_x86_64.zip" && unzip -o -q "$dir/p.zip" -d "$dir"; }
      echo "$dir/pmtiles.exe" ;;
    Linux)
      [ -x "$dir/pmtiles" ] || { curl -sSfL "$base/go-pmtiles_${GOPMTILES_VER}_Linux_x86_64.tar.gz" | tar -xz -C "$dir" pmtiles; }
      echo "$dir/pmtiles" ;;
    *) echo "Nieobsługiwany system: ustaw PMTILES na ścieżkę do pmtiles (go-pmtiles)." >&2; return 1 ;;
  esac
}

build_tiles() {
  echo "== kafle PMTiles =="
  local pm build
  pm="$(find_pmtiles)"
  if [ -n "${PM_BUILD:-}" ]; then
    build="$PM_BUILD"
  else
    build=""
    for back in 0 1 2; do
      d="$(date -u -d "-$back day" +%Y%m%d 2>/dev/null || date -u -v-${back}d +%Y%m%d)"
      if curl -sfI "https://build.protomaps.com/$d.pmtiles" >/dev/null; then build="$d"; break; fi
    done
    [ -n "$build" ] || { echo "Brak dziennego pliku na build.protomaps.com (ustaw PM_BUILD)." >&2; return 1; }
  fi
  echo "Zestaw Protomaps: $build, zoom 0-$MAXZOOM"
  # bbox dla pmtiles: min_lon,min_lat,max_lon,max_lat
  IFS=, read -r la0 lo0 la1 lo1 <<<"$BBOX"
  "$pm" extract "https://build.protomaps.com/$build.pmtiles" "$ROOT/data/tiles/warszawa.pmtiles" \
    --bbox="$lo0,$la0,$lo1,$la1" --maxzoom="$MAXZOOM"
  ls -l "$ROOT/data/tiles/warszawa.pmtiles"
  # Szerszy podkład (cała Warszawa z okolicami) dla panelu web i aplikacji: po zmianie skopiuj go do
  # mobile/assets/map/region.pmtiles i popraw pmtilesAssetBytes w mobile/lib/map/vector_base.dart.
  IFS=, read -r la0 lo0 la1 lo1 <<<"$REGION_BBOX"
  "$pm" extract "https://build.protomaps.com/$build.pmtiles" "$ROOT/data/tiles/region.pmtiles" \n    --bbox="$lo0,$la0,$lo1,$la1" --maxzoom="$MAXZOOM"
  ls -l "$ROOT/data/tiles/region.pmtiles"
}

build_assets() {
  echo "== czcionki i ikony =="
  local raw="https://raw.githubusercontent.com/protomaps/basemaps-assets/$ASSETS_REF"
  local out="$ROOT/data/map-assets" f r s
  mkdir -p "$out/sprites/v4"
  for f in "Noto Sans Regular" "Noto Sans Medium" "Noto Sans Italic"; do
    mkdir -p "$out/fonts/$f"
    for r in 0-255 256-511; do
      curl -sSf -o "$out/fonts/$f/$r.pbf" "$raw/fonts/${f// /%20}/$r.pbf"
    done
  done
  curl -sSf -o "$out/fonts/OFL.txt" "$raw/fonts/OFL.txt"
  for s in dark.json dark.png dark%402x.json dark%402x.png light.json light.png light%402x.json light%402x.png; do
    curl -sSf -o "$out/sprites/v4/${s//%40/@}" "$raw/sprites/v4/$s"
  done
}

for s in "${steps[@]}"; do
  case "$s" in
    graph) build_graph ;;
    tiles) build_tiles ;;
    assets) build_assets ;;
    *) echo "Nieznany krok: $s (graph|tiles|assets)" >&2; exit 2 ;;
  esac
done
echo "Gotowe."

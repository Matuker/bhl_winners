# Dane map: źródła, licencje, odtwarzanie

Wszystkie pliki leżą w repozytorium i działają offline. Odtworzenie jedną komendą (wymaga sieci, `curl`, `cargo`):

```
scripts/build-data.sh            # graph + tiles + assets
scripts/build-data.sh tiles      # tylko wybrany krok
```

| Plik | Zawartość | Rozmiar | Źródło |
|---|---|---|---|
| `data/graph/warszawa.szg` | graf drogowy `SZG1` (48 164 węzły, 50 446 odcinków, 663 odcinki-mosty, 1 silnie spójna składowa, 0 węzłów bez wyjścia lub wejścia) | 0,99 MB | OpenStreetMap przez Overpass API |
| `data/tiles/warszawa.pmtiles` | kafle wektorowe MVT, zoom 0–14, bbox `52.185,20.94,52.275,21.09` | 7,7 MB | Protomaps (dzienny zestaw 20261205) |
| `data/map-assets/fonts/{Noto Sans Regular,Noto Sans Medium,Noto Sans Italic}/{0-255,256-511}.pbf` | glify czcionek (polskie znaki) | ok. 0,6 MB razem | protomaps/basemaps-assets |
| `data/map-assets/sprites/v4/dark{,@2x}.{json,png}` | ikony stylu ciemnego | ok. 50 kB | protomaps/basemaps-assets |

Panel czyta czcionki spod `/data/map-assets/fonts/{fontstack}/{range}.pbf`, ikony spod `/data/map-assets/sprites/v4/dark`.

## Graf (`sz-tools osm2graph`)

`sz-tools osm2graph --bbox 52.185,20.94,52.275,21.09 --out data/graph/warszawa.szg`. Surowa odpowiedź Overpass jest zapisywana poza repozytorium (katalog tymczasowy, `--cache`), więc powtórki nie odpytują serwera. Reguły: `highway` = motorway, trunk, primary, secondary, tertiary, unclassified, residential i `*_link`; drogi z `access=no|private` pominięte; klasy 0–6 w tej kolejności (link dziedziczy klasę); prędkość 80 km/h dla klas 0–1, 50 dla 2–4, 30 dla 5–6, nadpisana przez liczbowe `maxspeed`; jednokierunkowość z `oneway` (także `-1`), ronda i autostrady domyślnie jednokierunkowe; most = `bridge` różne od `no` (obejmuje też wiadukty); zostaje największa SILNIE spójna składowa (z uwzględnieniem jednokierunkowości; odcinki z węzłem poza nią odpadają, numeracja jest przeliczana). Węzły spoza bbox, do których dochodzą drogi przecinające granicę, są zachowane.

Kontrola: `sz-tools inspect data/graph/warszawa.szg`, `sz-tools snap --scenario data/scenario/warszawa.json --graph data/graph/warszawa.szg`.

## Licencje i atrybucja

- **OpenStreetMap** (graf i kafle): dane © współtwórcy OpenStreetMap, licencja ODbL 1.0, https://www.openstreetmap.org/copyright. Graf `warszawa.szg` jest bazą pochodną, więc podlega ODbL (udostępnianie na tej samej licencji, atrybucja). Mapa w panelu i aplikacji musi pokazywać „© OpenStreetMap”.
- **Protomaps** (kafle): zestaw podstawowy Protomaps zbudowany z OpenStreetMap i Natural Earth (domena publiczna); wymagana atrybucja OSM jak wyżej. Narzędzie `pmtiles` (go-pmtiles, BSD-3) jest pobierane do katalogu tymczasowego i nie jest w repozytorium.
- **Czcionki** (Noto Sans, glify PBF): SIL Open Font License 1.1, tekst w `data/map-assets/fonts/OFL.txt`.
- **Ikony** (sprite): pochodna zestawu tangrams/icons na licencji MIT, publikowana w protomaps/basemaps-assets.

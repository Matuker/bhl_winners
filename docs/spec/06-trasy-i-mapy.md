# 06 — Trasy, utrudnienia, mapy

## 1. Decyzja

**Graf drogowy miasta jest na każdym urządzeniu.** Telefon sam liczy trasę i objazd, także offline. Serwer używa tego samego pliku do macierzy czasów dla planisty.

| Wariant | Ocena |
|---|---|
| Graf na urządzeniu (wybrany) | Reaguje na blokadę zgłoszoną przed minutą przez mesh; trasy nie są przesyłane; ok. 1 MB |
| Trasy alternatywne pobrane z góry | Nie znają nowych blokad; rosną z liczbą zleceń; wymagają serwera przy każdej zmianie |

## 2. Format grafu `warszawa.szg`

Binarny, little endian.

| Sekcja | Zawartość | Rozmiar |
|---|---|---|
| Nagłówek | `"SZG1"`, `n_nodes: u32`, `n_edges: u32`, bbox: 4 × `i32` (stopnie × 10⁶: min_lat, min_lon, max_lat, max_lon) | 28 B |
| Węzły | `lat_e6: i32`, `lon_e6: i32` | 8 B × n |
| Odcinki | `a: u32`, `b: u32`, `len_m: u16`, `speed_kmh: u8`, `flags: u8` | 12 B × m |

- `flags`: bit 0 = jednokierunkowa (a→b); bity 1–3 = klasa drogi (0 autostrada … 6 lokalna); bit 4 = most.
- **`edge_id` to indeks odcinka w pliku.** Zdarzenie `ObstructionObs` odwołuje się do niego. Blokada dotyczy obu kierunków.
- Czas przejazdu odcinka w sekundach, w arytmetyce całkowitej: `ceil(len_m · 36 / (speed_kmh · 10))`. Rust i Dart muszą użyć dokładnie tego wzoru (wektor `routing_pairs.json`; zgodność sprawdzamy po sekundach).
- Zachowujemy wszystkie węzły geometrii (bez ściągania węzłów stopnia 2), żeby linia trasy wyglądała jak ulica.
- Zgodność wersji: `GET /v1/bootstrap` zwraca `graph_sha256`. W MVP jest jedna wersja pliku, wbudowana w aplikację.

**Budowa:** `sz-tools osm2graph --bbox 52.185,20.94,52.275,21.09 --out data/graph/warszawa.szg`. Źródło: Overpass API, drogi `highway` = motorway, trunk, primary, secondary, tertiary, unclassified, residential oraz ich łączniki. Prędkości z klasy drogi (50 km/h w mieście, 30 km/h lokalne, 80 km/h trasy szybkiego ruchu), jednokierunkowość z `oneway`, mosty z `bridge`. Narzędzie zostawia największą spójną składową. Oczekiwany rozmiar: 30–50 tys. węzłów, ok. 1 MB.

## 3. Routing

| Funkcja | Rust (`sz-routing`) | Dart (`mobile/lib/routing/`) |
|---|---|---|
| Wczytanie grafu, lista sąsiedztwa | tak | tak |
| Najbliższy węzeł i najbliższy odcinek dla punktu | tak | tak |
| Najkrótsza czasowo trasa z pominięciem zablokowanych odcinków | Dijkstra | A* (heurystyka: odległość / 80 km/h) |
| Macierz czasów wiele-do-wielu | tak | nie |

Najbliższy odcinek szukamy przez siatkę przestrzenną (komórki ok. 200 m), nie liniowo. Brak trasy to wynik, nie błąd: planista dostaje `u32::MAX`, a kierowca komunikat „Brak przejazdu — skontaktuj się ze spedytorem”.

## 4. Utrudnienia i wiarygodność

**Zgłoszenie:** kierowca dotyka „Zgłoś utrudnienie”. Aplikacja bierze pozycję GPS, przyciąga ją do najbliższego odcinka i zapisuje `ObstructionObs{edge_id, kind: BLOCKED, passable: false}`. Przez 5 sekund można doprecyzować rodzaj (zalane, most, wypadek, zator).

**Wiarygodność** odcinka liczymy z ostatnich, niewygasłych obserwacji **różnych autorów**:

```
c = (1 − Π (1 − t_i))  ·  Π (1 − t_j)
      po autorach „nieprzejezdne”    po autorach „przejezdne”
```

Zaufanie `t` według roli: kierowca 0,5; spedytor 0,6; sztab 1,0.

| Sytuacja | c | Poziom | W interfejsie |
|---|---|---|---|
| 1 kierowca | 0,50 | niepotwierdzone | 1 z 3 segmentów, linia przerywana |
| 2 kierowców | 0,75 | prawdopodobne | 2 z 3 segmentów |
| 3 kierowców albo sztab | ≥ 0,875 | potwierdzone | 3 z 3 segmentów, linia ciągła |
| 2 kierowców + 1 „przejezdne” | 0,375 | niepotwierdzone | 1 z 3, nie blokuje tras |

Progi: `< 0,5` nie blokuje tras; `≥ 0,5` blokuje; `≥ 0,75` prawdopodobne; `≥ 0,85` potwierdzone.

- **Blokuje routing od `c ≥ 0,5`**, czyli już jedno zgłoszenie kierowcy powoduje **propozycję** objazdu. Uzasadnienie: propozycja nic nie kosztuje, a wjazd w zalaną ulicę tak.
- **Niezależność potwierdzeń** gwarantują podpisy: jeden autor to jeden głos, a pisać mogą tylko zweryfikowane klucze. To jest nasze odsiewanie fałszywych alarmów.
- **Wygasanie:** obserwacja żyje `ttl_s` (2 h, w demo 10 min). Każde kolejne potwierdzenie ma własny czas, więc wpis żyje tak długo, jak ktoś go potwierdza. Gdy wszystkie obserwacje wygasną, odcinek wraca do grafu.
- **Prośba o potwierdzenie:** kierowca w promieniu 150 m od utrudnienia, którego sam nie oceniał, widzi pytanie „Nadal nieprzejezdne?” z dwoma dużymi przyciskami.

## 5. Dynamiczne przeliczanie tras

**Na telefonie kierowcy** (offline):

1. Zmienia się zbiór odcinków blokujących (nowe zdarzenie z meshu albo wygaśnięcie).
2. Jeśli bieżąca trasa przechodzi przez zablokowany odcinek, aplikacja liczy nową.
3. Kierowca widzi propozycję: „Objazd: +4 min, omija most Śląsko-Dąbrowski (zgłoszenie 2 kierowców, sprzed 3 min)” z przyciskami **Jadę objazdem** i **Zostaję**.
4. Trasa zmienia się dopiero po dotknięciu. To ta sama zasada co przy kolejce.

**Na serwerze:** zmiana zbioru blokad wyzwala przeliczenie macierzy i planisty. Zamrożone przydziały zostają, zmieniają się ich czasy dojazdu i ewentualnie podpowiedzi dla zleceń wolnych. Panel pokazuje nowe linie tras i spóźnienia.

## 6. Mapy offline

| Warstwa | Panel web | Aplikacja mobilna |
|---|---|---|
| Podkład A | MapLibre GL JS + PMTiles, ciemny styl | `flutter_map` + kafle wektorowe z PMTiles, ciemny styl |
| Podkład B | — | **mapa schematyczna z grafu**: odcinki klas 0–4 jako linie, pozostałe od zoomu 15; Wisła jako tło z bbox |
| Dane | `data/tiles/region.pmtiles` (cała Warszawa z okolicami; zapasowo `warszawa.pmtiles`) podawany przez serwer z obsługą `Range` | ten sam `region.pmtiles` wbudowany w aplikację (`mobile/assets/map/`), kopiowany do katalogu danych przy pierwszym uruchomieniu |
| Czcionki i ikony | `data/map-assets/`, podawane przez serwer | wbudowane w aplikację |

- Kafle: wycinek z publicznego zestawu Protomaps narzędziem `pmtiles extract` dla bbox z sekcji 2, zoom do 14. Oczekiwany rozmiar 15–25 MB.
- Podkład jest szerszy niż graf drogowy (obszar operacyjny, bbox z sekcji 2): `region.pmtiles` powstaje dla `REGION_BBOX` (`scripts/build-data.sh`). W aplikacji środek mapy można przesuwać w zasięgu pliku kafli (odczytanym z jego nagłówka), a mapa bez treści otwiera się na obszarze grafu; na podkładzie schematycznym granicą zostaje bbox grafu. Po wymianie pliku: skopiować go do `mobile/assets/map/region.pmtiles` i poprawić stałą `pmtilesAssetBytes` w `mobile/lib/map/vector_base.dart` (pilnuje tego test).
- Styl panelu nie może odwoływać się do żadnego adresu w internecie: czcionki (zakresy 0–255 i 256–511, żeby były polskie znaki) i ikony leżą lokalnie.
- **Kolejność w paczce mobilnej M6:** najpierw podkład B (pewny, bez zależności), potem podkład A w limicie 30 minut. Jeśli A nie zadziała w limicie, paczka zgłasza to orkiestratorowi, a o podkładzie domyślnym decyduje człowiek (rozdz. 09, sekcja 9). Warstwy tras, punktów i utrudnień są niezależne od podkładu.
- Mapa schematyczna jest też trybem oszczędnym: nie dekoduje kafli i nie wymaga pliku 20 MB.

## 7. Warstwy nad podkładem (wspólne zasady)

| Warstwa | Wygląd |
|---|---|
| Punkty pomocy | ikona rodzaju + kolor dostępności + etykieta wieku; kształt ikony różny dla każdego rodzaju (nie tylko kolor) |
| Trasa bieżąca | gruba linia jasna; proponowany objazd: linia przerywana w kolorze akcentu |
| Utrudnienia | odcinek podświetlony, ikona rodzaju, segmenty wiarygodności, wiek |
| Pojazdy (panel) | znacznik z nazwą; wyszarzony, gdy ostatni kontakt > 5 min, z czasem od kontaktu |
| Magazyny | tylko panel i kierowca; nigdy w roli mieszkańca |

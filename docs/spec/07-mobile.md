# 07 — Aplikacja mobilna (Flutter)

Jedna aplikacja, trzy role: **kierowca**, **placówka**, **mieszkaniec**. Android jest celem demo. Aplikacja musi też uruchamiać się na Windows (weryfikacja przez agentów, zapasowe urządzenie w demo) — bez Nearby, z transportem LAN.

## 1. Warstwy

```
ui/         motyw, wspólne widżety
features/   driver/  facility/  resident/  connectivity/
app/        start, wybór roli i tożsamości, SyncEngine
contracts/  AppRepository, modele widoków, PeerLink        ← kontrakt, zmienia orkiestrator
domain/     LiveRepository: projekcja zdarzeń na modele widoków
routing/    graf, A*
map/        podkład mapy i warstwy
transport/  nearby/  lan/  server/  scheduler/
core/       kodek, podpisy, zegar, zaufanie, priorytety, zakresy, magazyn, sesja
gen/        kod wygenerowany z proto (commitowany)
mock/       MockRepository z danymi wzorcowymi
```

Ekrany znają tylko `contracts/`. Dzięki temu powstają równolegle z rdzeniem, na `MockRepository`.

## 2. Pakiety

| Potrzeba | Pakiet |
|---|---|
| Stan | `flutter_riverpod` (bez generatora kodu) |
| Baza | `sqlite3`, `sqlite3_flutter_libs`, `path_provider` |
| Podpisy, skróty | `cryptography` |
| Protobuf | `protobuf` (kod w `gen/`) |
| Mesh | `nearby_connections`, `permission_handler` |
| HTTP | `http` |
| Mapa | `flutter_map`, `latlong2`; dla podkładu A `vector_map_tiles` + `vector_map_tiles_pmtiles` |
| Pozycja, bateria | `geolocator`, `battery_plus` |

Wersje dobiera `flutter pub add` do zainstalowanego Fluttera 3.35.6. Nie aktualizujemy SDK w trakcie hackathonu. Kompresja paczek: `zlib` z `dart:io`.

## 3. Kontrakty Dart

```dart
// contracts/peer_link.dart — transport przenosi bajty i nic nie wie o zdarzeniach
enum TransportKind { nearby, lan }
abstract class PeerLink {
  String get peerId;                    // identyfikator transportu
  TransportKind get kind;
  Stream<Uint8List> get frames;         // jedna ramka = jeden element
  Future<void> send(Uint8List frame);   // do 32 KB
  Future<void> close();
}
abstract class MeshTransport {
  TransportKind get kind;
  Stream<PeerLink> get links;           // nowe połączenia, obie strony
  Stream<int> get peersInRange;
  Future<void> start();                 // rozgłaszanie + wykrywanie
  Future<void> stop();
}

// contracts/app_repository.dart — jedyne API, które widzą ekrany
abstract class AppRepository {
  Identity get identity;                                  // rola, nazwa, siteId / vehicleId
  Stream<SyncStatus> get syncStatus;
  Stream<List<SiteVM>> get sites;                         // publiczne punkty ze statusem
  Stream<List<AnnouncementVM>> get announcements;
  Stream<List<ObstructionVM>> get obstructions;

  // placówka
  Stream<List<NeedVM>> get myNeeds;
  Future<void> setMyStatus(Availability avail, List<Product> lacking, String note);
  Future<void> reportNeed({required Product product, required int qty, required int lastsMin,
                           bool lifeThreat = false, int ratePerH = 0, String note = ''});
  Future<void> confirmDelivery(int orderId, {required int qtyReceived, int lastsMin = 0});

  // kierowca
  Stream<List<QueueItemVM>> get queue;                    // tylko potwierdzone przez kierowcę
  Stream<List<ProposalVM>> get proposals;                 // ADD i CANCEL czekające na decyzję
  Future<void> answerProposal(int proposalId, bool accept);
  Future<void> progress(int orderId, Stage stage);
  Future<void> reportObstruction({ObstructionKind kind = ObstructionKind.BLOCKED, LatLng? at});
  Future<void> voteObstruction(int edgeId, {required bool passable});
  Stream<RerouteVM?> get rerouteProposal;                 // liczone lokalnie
  Future<void> answerReroute(bool accept);

  // demo i diagnostyka
  Future<void> setServerCut(bool cut);                    // „odetnij serwer”
  Future<void> injectFake(FakeVariant variant);           // wyślij fałszywkę do sąsiadów
}

// Każdy model widoku z informacją ma pole `info`.
class InfoVM { final DateTime at; final String authorLabel; final Via via; }
class SyncStatus {
  final DateTime? lastServerContact; final int peersInRange; final int pendingOut;
  final int relayedCount; final Map<String, int> rejected; final SyncMode mode; final bool serverCut;
  final int bytesIn; final int bytesOut;
}
```

Pełne definicje modeli widoków (`SiteVM`, `NeedVM`, `QueueItemVM`, `ProposalVM`, `ObstructionVM`, `RerouteVM`, `Identity`) powstają w fali 0 w `contracts/models.dart` i odpowiadają polom z rozdz. 05, sekcja 4.

## 4. Synchronizacja i energia

`SyncEngine` łączy `Node` (rdzeń) z transportami: dla każdego `PeerLink` prowadzi sesję z rozdz. 03, a gdy serwer jest osiągalny, wykonuje `POST /v1/sync`.

| Tryb | Mesh | Serwer | GPS | Kiedy |
|---|---|---|---|---|
| **demo** | ciągle | co 3 s | co 2 s w trakcie zlecenia | przełącznik w ekranie łączności; domyślny w buildzie demo |
| **normalny** | okno 15 s co 60 s | co 30 s | filtr 25 m; wyłączony bez aktywnego zlecenia | domyślny |
| **oszczędny** | okno 10 s co 5 min | co 2 min | tylko w trakcie zlecenia, filtr 100 m | bateria < 20% albo ręcznie |

- Lokalne zdarzenie klasy 0 albo 1 otwiera okno synchronizacji natychmiast, niezależnie od trybu.
- Telemetria przeskoków działa tylko w trybie demo.
- Ciemny motyw jest jedynym motywem (mniejszy pobór na ekranach OLED, lepsza czytelność w nocy).
- Mieszkaniec nie używa GPS w tle; pozycja służy tylko do sortowania listy „najbliżej mnie”.

**Nearby Connections:** strategia `P2P_CLUSTER`, identyfikator usługi `pl.sztafeta.mesh`. Każde urządzenie jednocześnie rozgłasza i wykrywa. Połączenia są przyjmowane automatycznie: bezpieczeństwo zapewniają podpisy zdarzeń, nie łącze. Jedna ramka to jedna wiadomość typu BYTES.

**Transport LAN:** rozgłoszenie UDP na porcie 47474 co 2 s (`SZ1|<device hex>|<port tcp>`), połączenie TCP inicjuje urządzenie o niższym identyfikatorze, ramki z 4-bajtową długością. Ekran łączności pozwala wpisać adres sąsiada ręcznie, gdy sieć blokuje rozgłoszenia.

**Uprawnienia Androida:** `BLUETOOTH_SCAN`, `BLUETOOTH_ADVERTISE`, `BLUETOOTH_CONNECT`, `NEARBY_WIFI_DEVICES`, `ACCESS_FINE_LOCATION`, `ACCESS_WIFI_STATE`, `CHANGE_WIFI_STATE`, `INTERNET`. Prosimy o nie raz, na ekranie startowym, z jednym przyciskiem „Włącz łączność awaryjną” i listą braków, jeśli użytkownik odmówi.

## 5. Zasady wizualne (wspólne z panelem)

| Zasada | Wartość |
|---|---|
| Tło / powierzchnia / tekst | `#0B0D10` / `#161A1F` / `#F5F7FA`; tekst drugorzędny `#A8B0BA` |
| Kontrast tekstu | co najmniej 7:1 dla treści, 4,5:1 dla etykiet pomocniczych |
| Pilność | krytyczna `#FF5A4F`, wysoka `#FFB020`, normalna `#4DA3FF`, niska `#8A94A0` — zawsze z ikoną i słowem |
| Stan pozytywny / akcent | `#3DDC84` / `#FFD60A` (główny przycisk: ciemny tekst na żółtym tle) |
| Typografia | czcionka systemowa; treść min. 16 sp; liczby kluczowe 28–40 sp, cyfry o stałej szerokości |
| Cel dotyku | min. 56 dp; główna akcja na dole ekranu, pełna szerokość, 64 dp |
| Hierarchia | jedna główna akcja na ekran; najważniejsza informacja na górze, największa |
| Kolor | nigdy jedynym nośnikiem znaczenia: kształt ikony + słowo |
| Język | krótkie polecenia w trybie rozkazującym: „Przyjmij”, „Zgłoś utrudnienie” |

**Wiek i źródło (`AgeTag`)** przy każdej informacji: „2 min · serwer”, „12 min · mesh”, „3 h · mesh”.

| Wiek | Wygląd |
|---|---|
| < 5 min | zielona kropka, tekst zwykły |
| 5–30 min | bez kropki, tekst zwykły |
| 30 min – 2 h | bursztynowy, ikona zegara |
| > 2 h | szary, dopisek „może być nieaktualne” |

**Wiarygodność (`CredibilityBar`)**: trzy segmenty + słowo („niepotwierdzone”, „prawdopodobne”, „potwierdzone”) + liczba zgłaszających.

**Pasek łączności** na górze każdego ekranu: „Serwer: 2 min temu · W pobliżu: 3 · Do wysłania: 4”. Dotknięcie otwiera ekran łączności.

## 6. Ekrany i liczba dotknięć

### Start (wspólny)

| Ekran | Akcja | Dotknięcia |
|---|---|---|
| Wybór roli | trzy duże kafle; mieszkaniec wchodzi od razu | 1 |
| Wybór tożsamości demo (kierowca, placówka) | lista ze scenariusza | 1 |
| Uprawnienia | „Włącz łączność awaryjną” | 1 |

### Kierowca

| Ekran | Zawartość | Główna akcja | Dotknięcia |
|---|---|---|---|
| **Kolejka** (start) | Karta bieżącego zadania: co, skąd, dokąd, termin z odliczaniem, kontakt. Niżej następne zadania. Na górze baner propozycji z wyjaśnieniem `why`. | **Przyjmij** / Odrzuć propozycję | 1 |
| | | **Odebrano** / **Dostarczono** (przycisk zmienia się z etapem) | 1 |
| | | **Zgłoś utrudnienie** (stały przycisk; rodzaj opcjonalnie w ciągu 5 s) | 1 (+1) |
| **Mapa** | Trasa, punkty, utrudnienia z wiarygodnością i wiekiem. Baner objazdu. Pytanie „Nadal nieprzejezdne?” w pobliżu utrudnienia. | **Jadę objazdem** / Zostaję | 1 |
| | | **Tak, nieprzejezdne** / Przejezdne | 1 |
| Szczegóły zadania | Pełne dane zlecenia, historia, wiek każdej informacji | — | — |
| Łączność | wspólny, sekcja niżej | — | — |

Baner „Sztab prosi o anulowanie Z-12” ma przyciski **Usuń z kolejki** / Zostaw. Kolejka nie zmienia się bez dotknięcia.

### Placówka

| Ekran | Zawartość | Główna akcja | Dotknięcia |
|---|---|---|---|
| **Moja placówka** (start) | Cztery duże przyciski stanu: Otwarte, Ograniczone, Brak miejsc, Zamknięte. Niżej „Czego brakuje” (przełączniki produktów). | zmiana statusu | 1 |
| **Zgłoś potrzebę** | Kafle produktów → ilość (krokowo, z wartością domyślną) i „Na ile wystarczy?” (1 h, 2 h, 6 h, 12 h, 24 h) → przełącznik „Zagrożenie życia” → **Wyślij** | zgłoszenie z wartościami domyślnymi | 3 |
| **Moje zgłoszenia** | Oś stanu każdego zgłoszenia: zapisane → dotarło do sztabu → kierowca potwierdził → w drodze → dostarczone. Każdy krok z wiekiem i źródłem. | **Potwierdź odbiór** | 1 |
| Mapa pomocy | jak u mieszkańca | — | — |

Zgłoszenie zapisuje się natychmiast lokalnie („Zapisane. Wyślemy, gdy pojawi się łączność”), bez czekania na sieć.

### Mieszkaniec (tylko odczyt)

| Ekran | Zawartość |
|---|---|
| **Mapa pomocy** (start) | Punkty z dostępnością i wiekiem; filtry rodzaju (woda, szpital, schronienie, punkt pomocy); przełącznik mapa / lista „najbliżej mnie” |
| Szczegóły punktu | Stan, czego brakuje, notatka, kontakt, wiek i źródło, odległość |
| Komunikaty sztabu | Lista z wiekiem; alarmy wyróżnione |
| **Twój telefon pomaga** | Liczba przekazanych komunikatów, liczba urządzeń w pobliżu, tryb energii, odrzucone fałszywki |

W roli mieszkańca nie ma ani jednej akcji zapisu.

### Łączność i diagnostyka (wspólny)

- Ostatni kontakt z serwerem, urządzenia w pobliżu, liczba zdarzeń do wysłania, bajty wysłane i odebrane.
- Odrzucone komunikaty według przyczyny.
- Tryb energii (demo, normalny, oszczędny).
- Sekcja demo: **Odetnij serwer**, **Wyślij fałszywkę do sąsiadów** (wariant: zły podpis, nieznany autor, brak uprawnień), adres serwera, ręczny adres sąsiada LAN, symulacja jazdy po trasie (×20).

Po odrzuceniu fałszywki telefon pokazuje krótki komunikat: „Odrzucono 1 komunikat: nieważny podpis”.

## 7. Zachowanie offline

- Każda akcja zapisuje zdarzenie lokalnie i od razu zmienia widok. Sieć nie blokuje interfejsu.
- Aplikacja po restarcie odtwarza stan z lokalnego dziennika.
- Brak serwera i sąsiadów nie jest błędem: pasek łączności pokazuje stan, ekrany działają na tym, co jest.

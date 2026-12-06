# 07 — Aplikacja mobilna (Flutter)

Jedna aplikacja, cztery role: **kierowca**, **placówka**, **magazynier**, **mieszkaniec**. **Rola nie jest wybierana w aplikacji: nadaje ją sztab** (rozdz. 05, sekcja 9), a urządzenie bez nadania jest mieszkańcem. Android jest celem demo. iOS ma Nearby przez bibliotekę Google dla iOS (sekcja 4, „Nearby na iOS”) — status R&D, współpraca z Androidem do potwierdzenia na telefonach. Aplikacja musi też uruchamiać się na Windows (weryfikacja przez agentów, zapasowe urządzenie w demo) — bez Nearby, z transportem LAN.

## 1. Warstwy

```
ui/         motyw, wspólne widżety
features/   driver/  facility/  warehouse/  resident/  connectivity/
app/        start, aktywacja urządzenia (IdentityService), SyncEngine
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

  // magazynier
  Stream<List<StockVM>> get myStock;                      // własny magazyn: ostatni wpis − wydania od tego czasu
  Stream<List<PickupVM>> get pickups;                     // zlecenia do wydania z mojego magazynu
  Future<void> setStock(Product product, int qty);        // StockSet, zakres bezpośredni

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

```dart
// contracts/identity_service.dart — skąd aplikacja wie, kim jest
abstract class IdentityService {
  Stream<Identity> get identity;                       // zmienia się, gdy dotrze KeyGrant albo KeyRevoked
  Future<String> requestEnrollment(String label);      // POST /v1/enroll → kod do pokazania sztabowi
  Future<void> activateDemo(DemoIdentity who);         // tylko build demo: klucz z frazy scenariusza
  Future<void> resetDevice();                          // tylko build demo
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
- Motywy: ciemny (domyślny w specyfikacji tokenów poniżej; mniejszy pobór na ekranach OLED, lepsza czytelność w nocy) i jasny (paleta jak jasny tryb panelu). Wybór „Systemowy / Ciemny / Jasny” jest w ekranie łączności, zapamiętany w ustawieniach (`ui.theme`); „Systemowy” (domyślnie) podąża za motywem systemu. Kolory tokenów poniżej to paleta ciemna; paleta jasna: `SzPalette.light` w `ui/tokens.dart`.
- Mieszkaniec nie używa GPS w tle; pozycja służy tylko do sortowania listy „najbliżej mnie”.

**Nearby Connections:** strategia `P2P_CLUSTER`, identyfikator usługi `pl.sztafeta.mesh`. Każde urządzenie jednocześnie rozgłasza i wykrywa. Połączenia są przyjmowane automatycznie: bezpieczeństwo zapewniają podpisy zdarzeń, nie łącze. Jedna ramka to jedna wiadomość typu BYTES.

**Transport LAN:** rozgłoszenie UDP na porcie 47474 co 2 s (`SZ1|<device hex>|<port tcp>`), połączenie TCP inicjuje urządzenie o niższym identyfikatorze, ramki z 4-bajtową długością. Ekran łączności pozwala wpisać adres sąsiada ręcznie, gdy sieć blokuje rozgłoszenia.

**Uprawnienia Androida:** `BLUETOOTH_SCAN`, `BLUETOOTH_ADVERTISE`, `BLUETOOTH_CONNECT`, `NEARBY_WIFI_DEVICES`, `ACCESS_FINE_LOCATION`, `ACCESS_WIFI_STATE`, `CHANGE_WIFI_STATE`, `INTERNET`. Prosimy o nie raz, na ekranie startowym, z jednym przyciskiem „Włącz łączność awaryjną” i listą braków, jeśli użytkownik odmówi.

**Nearby na iOS:** wtyczka `nearby_connections` 4.3.0 ma tylko Androida. Na iOS ten sam kanał (`nearby_connections`, `nearby_connections/events`) obsługuje `ios/Runner/NearbyConnectionsBridge.swift` na pakiecie Swift `NearbyConnections` (github.com/google/nearby, przypięty do rewizji w `project.pbxproj`), więc `NearbyTransport` jest wspólny. Biblioteka iOS używa BLE (GATT/L2CAP), Wi-Fi LAN (Bonjour) i AWDL; Bluetooth klasycznego na iOS nie ma, więc z Androidem w trybie samolotowym zostaje tylko BLE (niesprawdzone na telefonach). Typy Bonjour w `Info.plist` (`NSBonjourServices`) to `"_" + HEX(SHA-256(serviceId)[0:6]) + "._tcp"` dla `pl.sztafeta.mesh` i `pl.sztafeta.mesh_UPGRADE` — zmiana identyfikatora usługi wymaga ich przeliczenia. Uprawnienia iOS: ekran startowy wymaga tylko Bluetooth (Nearby) i przy okazji prosi o lokalizację (GPS) — jej odmowa nie wyłącza Nearby; zgodę na sieć lokalną system pyta sam przy pierwszym użyciu. Kanał radia na iOS (`RadioBridge.swift`) zgłasza tylko Bluetooth: trybu samolotowego nie da się odczytać, a lokalizacja nie jest potrzebna do Nearby. Rozgłoszenie UDP transportu LAN wymaga na iPhonie uprawnienia `com.apple.developer.networking.multicast` (wniosek do Apple), więc LAN działa tam tylko z ręcznym adresem sąsiada.

**Budowanie iOS (Flutter 3.35.6, Xcode 27):** minimum iOS 15 (Xcode 27 nie przyjmuje niższego; `Podfile` podnosi też pody). Aplikacja używa cyklu życia UIScene (`FlutterSceneDelegate` + storyboard sceny w `Info.plist`, wtyczki rejestruje `pluginRegistrant` w `AppDelegate`) — bez tego iOS 27 zamyka ją przy starcie. `flutter build ios --simulator` pada na `lipo -verify_arch` z Xcode 27 (dwie architektury naraz); działa `flutter run -d <symulator>` albo `xcodebuild` z konkretnym symulatorem. Dwa symulatory na jednym Macu nie połączą się przez Nearby: biblioteka iOS ignoruje Bonjour z interfejsu loopback; do prób potrzebny co najmniej jeden fizyczny iPhone.

## 5. Zasady wizualne (wspólne z panelem)

### Kierunek wizualny: minimalistyczny i profesjonalny, a przy tym efektowny

To hackathon, więc interfejs ma przyciągać wzrok — ale precyzją i ruchem, który coś znaczy, nie ozdobnikami. Wzorzec: narzędzie operacyjne (dyspozytornia, kokpit), nie strona marketingowa.

**Skąd bierze się efekt (zaplanowane momenty):**

| Moment | Gdzie | Co przyciąga wzrok |
|---|---|---|
| Dane w ruchu | widok topologii | komunikaty lecące między węzłami z licznikiem bajtów; fałszywka odbijająca się na czerwono |
| Plan, który się nie rozsypuje | panel sztabu | po odmowie przesuwa się jedna pozycja, reszta stoi; zmiana podświetlona przez 2 s |
| Objazd | mapa kierowcy i panelu | stara trasa gaśnie, nowa rysuje się wzdłuż ulic |
| Czas | listy potrzeb i ofert | odliczania co sekundę cyframi o stałej szerokości; lista przestawia się płynnie, gdy rośnie pilność |
| Pewność | telefon | pełnoekranowe, spokojne potwierdzenia: „Zapisane”, „Rola nadana przez sztab” |

**Reguły:**

- Jedna czcionka: Inter, wbudowana lokalnie (bez pobierania z sieci), cyfry tabelaryczne. Hierarchia rozmiarem i grubością, nie kolorem.
- Paleta neutralna + **jeden akcent** (`#4DA3FF`: trasa, dane w ruchu, element aktywny). Kolory znaczeniowe (czerwony, bursztynowy, zielony) wyłącznie dla stanu.
- Główny przycisk: jasny (`#F2F4F7`) z ciemnym tekstem. Wyróżnia go kontrast, nie kolor.
- Powierzchnie płaskie: obramowanie 1 px, promień 6–8 px, bez cieni. Odstępy w siatce 4/8 px.
- Jeden zestaw ikon konturowych w każdej aplikacji (Material Symbols Outlined w mobilnej, Lucide w panelu), jedna grubość linii.
- Ruch tylko wtedy, gdy niesie informację (zmiana stanu, przepływ danych); 150–250 ms, bez odbić i pulsowania w tle.
- Teksty krótkie i rzeczowe, po polsku, bez wykrzykników.

**Czego nie robimy:** gradientów, efektu szkła i rozmycia, poświat, emoji w roli ikon, ilustracji ozdobnych, wielkich zaokrąglonych kart z cieniem, wyśrodkowanych haseł powitalnych, drugiego koloru akcentu, animacji „bo ładnie”.

**Wzornik:** paczki S2 i S3 oddają ekran ze wszystkimi komponentami naraz. Oglądasz go na bramce G0 (2 minuty), zanim sześć paczek ekranów powieli ten styl.

| Zasada | Wartość |
|---|---|
| Tło / powierzchnia / tekst | `#0B0D10` / `#161A1F` / `#F5F7FA`; tekst drugorzędny `#A8B0BA` |
| Kontrast tekstu | co najmniej 7:1 dla treści, 4,5:1 dla etykiet pomocniczych |
| Pilność | krytyczna `#FF5A4F`, wysoka `#FFB020`, normalna i niska bez koloru (tekst zwykły i przygaszony) — zawsze z ikoną i słowem |
| Stan pozytywny / akcent / główny przycisk | `#3DDC84` / `#4DA3FF` / jasny `#F2F4F7` z ciemnym tekstem |
| Typografia | Inter (wbudowana); treść min. 16 sp; liczby kluczowe 28–40 sp, cyfry o stałej szerokości |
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

### Start i aktywacja (wspólny)

Aplikacja nie pyta o rolę. Po instalacji otwiera się jako mieszkaniec i od razu pokazuje mapę pomocy.

| Ekran | Zawartość | Akcja | Dotknięcia |
|---|---|---|---|
| Uprawnienia | co i po co włączamy; lista braków po odmowie | „Włącz łączność awaryjną” | 1 |
| **Aktywacja urządzenia** (z menu; dla placówek i kierowców) | kod urządzenia dużą czcionką, np. `7F3A-91C2`, i instrukcja: „Podaj ten kod sztabowi. Rola pojawi się sama.” Stan: czeka / nadano | „Poproś o rolę” | 1 |
| Po nadaniu | pełnoekranowe potwierdzenie „Rola nadana przez sztab: Kierowca K3 · SpedPol”, potem ekran startowy roli | — | 0 |
| **Aktywacja demo** (tylko build demo, w sekcji demo ekranu łączności) | lista tożsamości ze scenariusza; zastępuje rejestrację przy przygotowaniu telefonów do pokazu | wybór | 1 |

- Nagłówek każdego ekranu roli pokazuje, kim jest urządzenie i skąd ma rolę: „Kierowca K3 · rola nadana przez sztab”.
- W aplikacji nie ma przełącznika ról. Zmiana roli urządzenia to unieważnienie jego klucza przez sztab i nowe nadanie dla nowego klucza (przy kilku nadaniach tego samego klucza obowiązuje pierwsze, rozdz. 03); w buildzie demo dodatkowo „Reset urządzenia”.
- Po `KeyRevoked` aplikacja wraca do roli mieszkańca i mówi dlaczego.

### Kierowca

| Ekran | Zawartość | Główna akcja | Dotknięcia |
|---|---|---|---|
| **Kolejka** (start) | Karta bieżącego zadania: co, skąd, dokąd, termin z odliczaniem, kontakt. Niżej następne zadania. Na górze baner propozycji z wyjaśnieniem `why`. | **Przyjmij** / Odrzuć propozycję | 1 |
| | | **Odebrano** / **Dostarczono** (przycisk zmienia się z etapem; przy włączonej symulacji jazdy działa dopiero na miejscu: do 100 m od punktu albo na końcu trasy, wcześniej jest wyłączony i mówi, dokąd dojechać) | 1 |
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

### Magazynier

| Ekran | Zawartość | Główna akcja | Dotknięcia |
|---|---|---|---|
| **Mój magazyn** (start) | Lista produktów: stan dużą liczbą, zarezerwowane, dostępne, `AgeTag` ostatniego wpisu. Na górze: „Stan dotarł do sztabu: 3 min temu” albo „Czeka na łączność ze sztabem”. | **+ / −** przy produkcie (przyjęcie, korekta) | 1 |
| Inwentaryzacja | Produkt → nowa wartość bezwzględna → **Zapisz** | zapis stanu | 2 |
| **Do wydania** | Zlecenia z tego magazynu: produkt, ilość, pojazd, przewidywany przyjazd, stan (zarezerwowane, w drodze po odbiór, odebrane) | — (tylko podgląd; odbiór potwierdza kierowca) | — |

Stan magazynu idzie wyłącznie bezpośrednio na serwer (nigdy przez mesh), więc pasek łączności magazyniera pokazuje osobno, czy telefon widzi serwer. Wydania nalicza aplikacja sama z potwierdzeń „Odebrano”.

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
- Bajty na łączu, przed kompresją i odpowiednik JSON dla ostatniej sesji i łącznie.
- Sekcja demo: **Aktywacja demo**, **Reset urządzenia**, **Odetnij serwer**, **Wyślij fałszywkę do sąsiadów** (wariant: zły podpis, nieznany autor, brak uprawnień), adres serwera, ręczny adres sąsiada LAN, symulacja jazdy po trasie (×20).

Po odrzuceniu fałszywki telefon pokazuje krótki komunikat: „Odrzucono 1 komunikat: nieważny podpis”.

## 7. Zachowanie offline

- Każda akcja zapisuje zdarzenie lokalnie i od razu zmienia widok. Sieć nie blokuje interfejsu.
- Aplikacja po restarcie odtwarza stan z lokalnego dziennika.
- Brak serwera i sąsiadów nie jest błędem: pasek łączności pokazuje stan, ekrany działają na tym, co jest.

## 8. Tryb samolotowy (obowiązkowy element pokazu)

Pokaz zawiera telefony w trybie samolotowym. Aplikacja musi w nim działać w pełni i jasno to komunikować.

| Wymaganie | Szczegół |
|---|---|
| Transport | Nearby Connections po Bluetooth: telefon w trybie samolotowym z ponownie włączonym Bluetooth. Włączone radio Wi-Fi (bez łączenia z siecią) przyspiesza transfer, ale nie jest wymagane. |
| Wykrycie stanu | Pasek łączności pokazuje „Tryb samolotowy · Bluetooth włączony · W pobliżu: 2”. Gdy Bluetooth jest wyłączony: baner „Włącz Bluetooth, żeby przekazywać dane” z przyciskiem otwierającym ustawienie (1 dotknięcie). |
| Lokalizacja | Usługi lokalizacji muszą być włączone, bo Android wymaga ich do wykrywania urządzeń w pobliżu; tryb samolotowy ich nie wyłącza. Brak → ten sam baner z przyciskiem. |
| Zachowanie | Żaden ekran nie czeka na sieć. Akcje zapisują się lokalnie i wychodzą przy pierwszym kontakcie. |
| Brama | Telefon-brama też jest w trybie samolotowym, z włączonym Wi-Fi do sieci sztabu. Wszystkie telefony w pokazie mają ikonę samolotu. |
| Mała przepustowość | Bluetooth przenosi niewiele; dlatego obowiązują priorytety i kompresja z rozdz. 03. Pełna synchronizacja scenariusza po Bluetooth ma się zmieścić w 10 s. |
| Obraz na projektorze | Ekran telefonu przez USB (np. `scrcpy`): działa w trybie samolotowym i nie używa sieci. |

To wymaganie podnosi Nearby Connections do zakresu „musi być”. Transport LAN nie jest jego automatycznym zamiennikiem: jeśli Nearby nie działa na telefonach demo, orkiestrator przedstawia stan i opcje, a decyzję podejmuje człowiek (rozdz. 09, sekcja 9).

# 03 — Model danych i protokół

Ten rozdział jest kontraktem między Rustem i Dartem. Zmienia go wyłącznie orkiestrator.

## 1. Koperta zdarzenia

```proto
syntax = "proto3";
package sztafeta.v1;

message SignedEvent {
  bytes body = 1;   // zserializowany EventBody; podpisujemy DOKŁADNIE te bajty
  bytes sig  = 2;   // Ed25519, 64 B
}

message EventBody {
  bytes   author = 1;  // AuthorId: 8 B = SHA-256(klucz publiczny)[0..8]
  uint64  seq    = 2;  // numer w dzienniku autora, od 1, bez dziur
  fixed64 hlc    = 3;  // zegar hybrydowy: (unix_ms << 16) | licznik
  uint32  ttl_s  = 4;  // czas ważności w sekundach; 0 = bez wygasania
  oneof payload {
    // zakres MESH
    KeyGrant          key_grant          = 10;
    KeyRevoked        key_revoked        = 11;
    SiteUpsert        site_upsert        = 12;
    SiteStatusSet     site_status        = 13;
    NeedReported      need               = 14;
    OrderSet          order              = 15;
    Proposal          proposal           = 17;
    ProposalAnswer    proposal_answer    = 18;
    OrderProgress     order_progress     = 19;
    DeliveryConfirmed delivery_confirmed = 20;
    ObstructionObs    obstruction        = 21;
    ChatMessage       chat               = 23;
    Announcement      announcement       = 24;
    PositionBeacon    beacon             = 25;
    // zakres BEZPOŚREDNI (40: tylko autor → serwer, nigdy przez mesh) i SERWER (41–43: nigdy nie wychodzi poza serwer)
    StockSet            stock_set     = 40;
    OfferIssued         offer_issued  = 41;
    OfferAnswered       offer_answered = 42;
    VehicleAvailability vehicle_avail = 43;
  }
}
```

Zasady:

- **Tożsamość zdarzenia** to para `(author, seq)`. Nie ma osobnego identyfikatora.
- **Podpis** obejmuje bajty pola `body` w postaci, w jakiej przyszły. Nikt nie serializuje ich ponownie przed weryfikacją ani przekazaniem dalej.
- **Priorytet** nie jest przesyłany. Wynika z typu i treści (sekcja 6).
- Zapis JSON identyfikatora: `"<autor hex 16 znaków>-<seq>"`, np. `"a1b2c3d4e5f60718-42"`.

## 2. Typy zdarzeń

```proto
enum Role { ROLE_UNSPECIFIED = 0; HQ = 1; DISPATCHER = 2; DRIVER = 3; FACILITY = 4; WAREHOUSE = 5; }
enum Product { PRODUCT_UNSPECIFIED = 0; WATER = 1; FOOD = 2; MEDS = 3; FUEL = 4; BLANKETS = 5; GENERATOR = 6; }
enum SiteKind { SITE_KIND_UNSPECIFIED = 0; HOSPITAL = 1; AID_POINT = 2; SHELTER = 3; WATER_POINT = 4; WAREHOUSE_SITE = 5; }
enum Availability { AVAILABILITY_UNSPECIFIED = 0; OPEN = 1; LIMITED = 2; FULL = 3; CLOSED = 4; }
enum ObstructionKind { OBSTRUCTION_KIND_UNSPECIFIED = 0; BLOCKED = 1; FLOODED = 2; BRIDGE_OUT = 3; ACCIDENT = 4; DEBRIS = 5; }
enum Stage { STAGE_UNSPECIFIED = 0; PICKED_UP = 1; DELIVERED = 2; FAILED = 3; }
enum ProposalKind { PROPOSAL_KIND_UNSPECIFIED = 0; ADD = 1; CANCEL = 2; }
enum OfferAnswer { OFFER_ANSWER_UNSPECIFIED = 0; ACCEPT = 1; REJECT = 2; EXPIRED = 3; }
enum OrderStatus { ORDER_STATUS_UNSPECIFIED = 0; ACTIVE = 1; CANCELLED = 2; }
enum WhyCode { WHY_UNSPECIFIED = 0; FASTEST = 1; ONLY_CAPACITY = 2; AFTER_REFUSAL = 3; UNCHANGED = 4; ONLY_AVAILABLE = 5; AFTER_EXPIRY = 6; }

message KeyGrant     { bytes pubkey = 1; Role role = 2; uint32 subject_id = 3; string name = 4; }
message KeyRevoked   { bytes author = 1; uint64 last_valid_seq = 2; }
message SiteUpsert   { uint32 site_id = 1; SiteKind kind = 2; string name = 3; sint32 lat_e5 = 4; sint32 lon_e5 = 5; string contact = 6; }
message SiteStatusSet{ uint32 site_id = 1; Availability avail = 2; repeated Product lacking = 3; string note = 4; optional uint32 free_places = 5; }
message NeedReported { uint32 site_id = 1; Product product = 2; uint32 qty = 3; uint32 lasts_min = 4;
                       bool life_threat = 5; uint32 rate_per_h = 6; string note = 7; uint64 supersedes_seq = 8; }
message OrderSet     { uint32 order_id = 1; uint32 version = 2; OrderStatus status = 3;
                       bytes need_author = 4; uint64 need_seq = 5; Product product = 6; uint32 qty = 7;
                       uint32 from_site = 8; uint32 to_site = 9; uint64 deadline_s = 10; bool critical = 11; }
message Proposal     { uint32 proposal_id = 1; ProposalKind kind = 2; uint32 order_id = 3; uint32 vehicle_id = 4;
                       uint32 position = 5; Why why = 6; }
// Wyjaśnienie jako kody: zdanie składa urządzenie z lokalnych szablonów (kilka bajtów zamiast ok. 100).
message Why          { WhyCode code = 1; uint32 alt_vehicle_id = 2; uint32 delta_min = 3; uint32 free_units = 4;
                       uint32 refused_carrier_id = 5; uint32 source_site = 6; bool far_source = 7; bool critical = 8; }
message ProposalAnswer    { uint32 proposal_id = 1; bool accept = 2; }
message OrderProgress     { uint32 order_id = 1; Stage stage = 2; }
message DeliveryConfirmed { uint32 order_id = 1; uint32 qty_received = 2; uint32 lasts_min = 3; }
message ObstructionObs    { uint32 edge_id = 1; ObstructionKind kind = 2; bool passable = 3; sint32 lat_e5 = 4; sint32 lon_e5 = 5; }
message ChatMessage       { bytes to = 1; string text = 2; }
message Announcement      { string text = 1; bool alarm = 2; }
message PositionBeacon    { uint32 vehicle_id = 1; sint32 lat_e5 = 2; sint32 lon_e5 = 3; uint32 battery_pct = 4; }

message StockSet            { uint32 site_id = 1; Product product = 2; uint32 qty = 3; }
message OfferIssued         { uint32 offer_id = 1; uint32 order_id = 2; uint32 carrier_id = 3; uint32 vehicle_id = 4;
                              uint32 from_site = 5; uint32 timeout_s = 6; }
message OfferAnswered       { uint32 offer_id = 1; OfferAnswer answer = 2; }
message VehicleAvailability { uint32 vehicle_id = 1; bool available = 2; }
```

Identyfikatory `site_id`, `order_id`, `proposal_id`, `offer_id`, `vehicle_id`, `carrier_id` nadaje sztab (serwer), więc są małymi liczbami i zajmują 1–2 bajty. Byty tworzone offline (potrzeba, obserwacja utrudnienia) identyfikuje zdarzenie, które je utworzyło. Ilości (`qty`) są w jednostkach ładunkowych zdefiniowanych w scenariuszu dla każdego produktu (np. 1 j.ł. wody = paleta 500 l).

### Kto może co napisać

Odbiorca odrzuca zdarzenie, którego autor nie ma odpowiedniej roli. Rola i podmiot pochodzą z `KeyGrant` podpisanego przez sztab.

| Zdarzenie | Dozwolony autor | Dodatkowy warunek | Zakres | Klasa | Domyślny TTL |
|---|---|---|---|---|---|
| `KeyGrant`, `KeyRevoked` | HQ | — | mesh | 0 | — |
| `SiteUpsert` | HQ | — | mesh | 3 | — |
| `SiteStatusSet` | FACILITY, HQ | placówka tylko dla własnego `site_id` | mesh | 3 | — |
| `NeedReported` | FACILITY | własny `site_id` | mesh | 0 jeśli `life_threat` lub `lasts_min ≤ 120`, inaczej 1 | — |
| `OrderSet` | HQ | — | mesh | 0 jeśli `critical`, inaczej 1 | — |
| `Proposal` | HQ | — | mesh | 1 | — |
| `ProposalAnswer` | DRIVER | pojazd z propozycji = podmiot autora | mesh | 1 | — |
| `OrderProgress` | DRIVER | zlecenie w kolejce autora | mesh | 1 | — |
| `DeliveryConfirmed` | FACILITY | `to_site` zlecenia = podmiot autora | mesh | 1 | — |
| `ObstructionObs` | DRIVER, DISPATCHER, HQ | — | mesh | 2 | 7200 s (demo: 600 s) |
| `Announcement` | HQ | — | mesh | 0 jeśli `alarm`, inaczej 3 | 86400 s |
| `ChatMessage` | każdy z kluczem | — | mesh | 4 | 86400 s |
| `PositionBeacon` | DRIVER | własny pojazd | mesh | 5 | 600 s |
| `StockSet` | WAREHOUSE, HQ | magazynier tylko dla własnego `site_id` | bezpośredni | 1 | — |
| `OfferIssued` | HQ | — | serwer | — | — |
| `OfferAnswered` | DISPATCHER (ACCEPT, REJECT), HQ (EXPIRED) | oferta dla firmy autora | serwer | — | — |
| `VehicleAvailability` | DISPATCHER | pojazd firmy autora | serwer | — | — |

Warunki zależne od stanu (kolumna „dodatkowy warunek” dla `ProposalAnswer`, `OrderProgress`, `DeliveryConfirmed`) sprawdza **projekcja**, nie warstwa zaufania: zdarzenie jest przyjmowane i przekazywane, ale nie zmienia stanu, jeśli warunek nie jest spełniony. Dzięki temu weryfikacja nie zależy od kolejności dotarcia zdarzeń.

**Trzy zakresy zdarzeń:**

| Zakres | Którędy podróżuje | Po co |
|---|---|---|
| mesh | telefon ↔ telefon i telefon ↔ serwer | wszystko, co musi dotrzeć bez infrastruktury |
| bezpośredni | tylko z urządzenia autora do serwera (`/v1/sync`); nie wchodzi do paczek mesh, serwer nie odsyła go innym | stany magazynów: mają dotrzeć do sztabu, ale nie mogą leżeć na cudzych telefonach |
| serwer | nie opuszcza serwera | oferty, dostępność floty |

Magazynier bez łączności z serwerem zapisuje stan lokalnie; zdarzenie wychodzi, gdy jego telefon zobaczy serwer. Przenoszenie stanów przez mesh wymagałoby szyfrowania dla sztabu i jest poza MVP.

### Rozmiary

| Element | Bajty |
|---|---|
| Nagłówek `EventBody` (autor 10, seq 2–3, hlc 9, ttl 0–4) | 21–26 |
| Koperta `SignedEvent` z podpisem | 68 |
| Narzut razem | ok. 92 |
| `NeedReported` (bez notatki) | ok. 105 |
| `SiteStatusSet` | ok. 100 |
| `ObstructionObs` | ok. 112 |
| `ProposalAnswer` | ok. 97 |
| `OrderSet` | ok. 125 |
| `Proposal` z wyjaśnieniem jako kody (`Why`) | ok. 110 (zdaniem byłoby ok. 185) |
| `KeyGrant` | ok. 150 |
| To samo zgłoszenie potrzeby w JSON z podpisem base64 | ok. 400 |

Podpis (64 B) dominuje i nie da się go skrócić. Serwer liczy „odpowiednik JSON” każdego zdarzenia, żeby widok topologii mógł pokazać oszczędność na prawdziwych liczbach.

## 3. Klucze i zaufanie

- **Korzeń zaufania:** klucz publiczny sztabu wgrany w aplikację (`data/scenario/warszawa.json`, pole `hq_pubkey`). Zdarzenia sztabu weryfikuje się bezpośrednio tym kluczem.
- **Pozostali autorzy:** odbiorca zna klucz publiczny autora z `KeyGrant`. Zdarzenie autora bez znanego nadania jest odrzucane; wróci przy następnej sesji, bo nie trafiło do „co mam”.
- **Rola jest nadawana, nie wybierana.** Jedynym źródłem roli jest `KeyGrant` podpisany przez sztab: jeden klucz, jedna rola, jeden podmiot. Gdy ten sam klucz dostał kilka nadań, obowiązuje pierwsze (o najniższym `seq` sztabu), tak samo w Rust i w Dart. Zmiana roli urządzenia wymaga więc unieważnienia klucza (`KeyRevoked`) i nowego nadania dla nowego klucza. Urządzenie bez nadania działa jako mieszkaniec (tylko odczyt). Aplikacja nie ma przełącznika ról. Przebieg nadania: rozdz. 05, sekcja 9 i rozdz. 07, sekcja 6.
- **Unieważnienie:** `KeyRevoked{author, last_valid_seq}`. Zdarzenia tego autora o `seq > last_valid_seq` są odrzucane i usuwane z magazynu. Reguła nie zależy od zegarów.
- **Klucze demo:** ziarno klucza = `SHA-256("sztafeta-demo/" + demo_seed + "/" + rola + "/" + subject_id)`, gdzie rola to `hq`, `dispatcher`, `driver`, `facility`, `warehouse`, a dla sztabu `subject_id = 0`. Serwer i aplikacja wyprowadzają te same klucze ze scenariusza. To wyłącznie tryb demo.

### Kolejność weryfikacji przy przyjęciu

1. Dekodowanie `SignedEvent` i `EventBody`; błąd → `Malformed`.
2. Autor znany (sztab albo `KeyGrant`); inaczej → `UnknownAuthor`.
3. Podpis Ed25519 nad `body`; inaczej → `BadSignature`.
4. Autor nieunieważniony dla tego `seq`; inaczej → `Revoked`.
5. Rola autora dozwolona dla typu (tabela wyżej); inaczej → `Unauthorized`.
6. Zakres: zdarzenie zakresu „serwer” przychodzące z meshu albo od bramy → `WrongScope`; zdarzenie zakresu „bezpośredni” przychodzące meshem → `WrongScope`.
7. `ttl_s > 0` i czas minął → `Expired` (nie zapisujemy).
8. Duplikat `(author, seq)` → pomijamy bez błędu. Te same `(author, seq)` z innymi bajtami: zostaje pierwsza wersja, licznik `equivocation` rośnie.
9. Zapis, potem projekcja.

Odrzucone zdarzenie nie jest zapisywane, wyświetlane ani przekazywane dalej. Każde odrzucenie zwiększa licznik według przyczyny; liczniki widać w ekranie łączności i w widoku topologii.

## 4. Zegar hybrydowy (HLC)

- Wartość 64-bitowa: 48 bitów czasu ściennego w ms, 16 bitów licznika.
- Nadanie: `hlc = max(ostatni + 1, czas_ścienny_ms << 16)`.
- Odbiór: `ostatni = max(ostatni, zdalny)`, ale tylko gdy część czasowa zdalnego nie wyprzedza lokalnego zegara o więcej niż 5 minut. Zdarzenie z dalekiej przyszłości jest zapisywane, lecz nie przestawia lokalnego zegara.
- Odpowiedź serwera na synchronizację zawiera `server_ms`; telefon z rozjechanym zegarem pokazuje to w ekranie łączności.
- **Wiek informacji** w interfejsie: `teraz − część czasowa hlc`, nie mniej niż 0.
- Tam, gdzie to możliwe, o kolejności decyduje `seq` autora, a nie czas (sekcja 7).

## 5. Uzgadnianie stanu

### Skrót stanu

```proto
message Have         { repeated AuthorRanges authors = 1; }
message AuthorRanges { bytes author = 1; repeated uint64 ranges = 2; }  // pary [od, do] włącznie, rosnąco
```

Typowo jeden autor to jedna para `[1, n]`, czyli ok. 16 B. Dwudziestu autorów to ok. 320 B. Zakresy zamiast samego maksimum są potrzebne, bo zdarzenia idą w kolejności priorytetów, a wygasłe nie idą wcale, więc w posiadanych numerach mogą być dziury.

### Ramki (telefon ↔ telefon)

```proto
enum Codec { RAW = 0; DEFLATE = 1; DEFLATE_DICT = 2; }
message Frame { oneof kind { Hello hello = 1; Batch batch = 2; Done done = 3; Have have = 4; } }
message Hello { uint32 proto = 1; bytes device = 2; string label = 3; uint32 max_bytes = 4;
                bytes  have_hash = 5;        // 8 B: skrót mojego stanu
                bytes  known_peer_hash = 6;  // skrót Twojego stanu, który pamiętam (puste = nie znam)
                uint32 dict = 7; }           // najwyższa wersja słownika kompresji, którą znam (0 = brak)
message Batch { bytes data = 1; Codec codec = 2; uint32 dict = 3; }   // data = EventList po kompresji
message EventList { repeated SignedEvent events = 1; }
message Done  { uint32 sent = 1; repeated HopReport hops = 2; }
```

- Jedna ramka to jedna wiadomość transportu. W strumieniu TCP ramkę poprzedza długość jako 4 bajty (big endian).
- `Batch` ma najwyżej **16 KB** po kompresji (limit Nearby to 32 KB na wiadomość). Nadawca wybiera najmniejszy z wariantów `Codec` (sekcja 9).
- `device` to losowe 8 B urządzenia, `label` to nazwa do widoku topologii (np. „Telefon placówki”).
- `have_hash = SHA-256(zserializowany Have, autorzy rosnąco)[0..8]`. Każde urządzenie pamięta `Have` i jego skrót dla 16 ostatnich rozmówców.

### Przebieg sesji (symetryczny)

1. Obie strony wysyłają `Hello` (ok. 35 B).
2. **Jeśli `have_hash` obu stron są równe, stany są identyczne:** obie wysyłają `Done` i sesja się kończy. Kontakt bez zmian kosztuje ok. 65–120 B łącznie (zależnie od długości nazw urządzeń w `Hello`; pomiar: 64 B z nazwami 2-znakowymi, 118 B z nazwami „Kierowca K3”) zamiast ok. 700 B.
3. W przeciwnym razie każda strona wysyła ramkę `Have` — chyba że `known_peer_hash` rozmówcy równa się jej własnemu `have_hash` (rozmówca pamięta ten stan z poprzedniego kontaktu). Strona, która podała `known_peer_hash`, trzyma wskazany stan do końca sesji i używa go, gdy `have_hash` rozmówcy się z nim zgadza (rozmówca pominie wtedy `Have`); nie wolno jej polegać na ponownym odczycie z pamięci rozmówców, bo równoległa sesja (drugie łącze do tego samego telefonu, trzeci telefon) mogła tymczasem podmienić wpis. O tym, czy rozmówca zna mój stan, decyduje skrót z mojego `Hello`, nie stan bieżący. Sesja, w której przez 15 s nie przyszła żadna ramka, jest zaczynana od nowa nowym `Hello` (telefon; chroni łącze przed trwałym zawieszeniem, także gdy rozmówca ma starszą wersję).
4. Każda strona wyznacza zdarzenia, których druga nie ma: zakres mesh, niewygasłe, posortowane według sekcji 6, do limitu `max_bytes` drugiej strony (0 = bez limitu). Limit liczy się przed kompresją. Każda runda wysyła co najmniej jedno zdarzenie, nawet gdy jest ono większe niż `max_bytes` drugiej strony; odbiorca musi przyjąć taką paczkę.
5. Wysyła je w ramkach `Batch`, a na końcu `Done`.
6. Odbiorca weryfikuje i zapisuje każde zdarzenie osobno. Zerwanie połączenia w dowolnej chwili niczego nie psuje: to, co doszło, jest ważne, a reszta pójdzie następnym razem.
7. Po dwóch `Done` sesja się kończy. Jeśli w trakcie pojawiły się nowe zdarzenia, zaczyna się kolejna runda od `Hello`.

### Telefon ↔ serwer (brama)

```proto
message SyncRequest  { Hello hello = 1; Have have = 2; Batch batch = 3; repeated HopReport hops = 4; }
message SyncResponse { bytes have_hash = 1; Have have = 2; Batch batch = 3; bool more = 4; bool need_have = 5;
                       uint32 rejected = 6; fixed64 server_ms = 7; }
```

`POST /v1/sync`, `Content-Type: application/x-protobuf`. Te same reguły co w meshu, zwinięte do jednego żądania:

- klient dołącza `have` tylko wtedy, gdy jego stan zmienił się od ostatniej udanej synchronizacji albo serwer o to poprosił (`need_have`, np. po restarcie serwera);
- serwer dołącza swoje `have` tylko wtedy, gdy `known_peer_hash` klienta jest nieaktualny;
- klient wysyła w `batch` zdarzenia, których serwerowi brakuje według zapamiętanego `Have` serwera;
- jeśli z odpowiedzi wynika, że serwerowi nadal czegoś brakuje, klient od razu wysyła drugie żądanie. Zbieżność w najwyżej dwóch rundach.

Synchronizacja bez zmian to ok. 40 B w każdą stronę plus nagłówki HTTP. Nagłówki są wtedy większe od treści, dlatego w trybie normalnym telefon pyta serwer co 30 s na jednym utrzymywanym połączeniu, a nie częściej.

### Telemetria przeskoków (tylko tryb demo)

```proto
enum Transport { TRANSPORT_UNSPECIFIED = 0; HTTP = 1; NEARBY = 2; LAN = 3; SIM = 4; }
message HopReport { bytes from_device = 1; bytes to_device = 2; string from_label = 3; string to_label = 4;
                    Transport transport = 5; uint32 bytes = 6; uint32 events = 7; uint32 rejected = 8;
                    fixed64 at_ms = 9; repeated EventKey sample = 10;
                    uint32 raw_bytes = 11; }   // rozmiar przed kompresją; `bytes` to rozmiar na łączu
message EventKey  { bytes author = 1; uint64 seq = 2; }
```

Odbiorca paczki zapisuje raport przeskoku. Raporty (ostatnie 50) są przekazywane w `Done` i w `SyncRequest`, więc docierają do serwera razem z danymi. Służą wyłącznie widokowi topologii. Nie są podpisane i nie wpływają na stan. W trybie oszczędnym są wyłączone.

## 6. Priorytety transmisji i wygasanie

Klasa wynika z tabeli w sekcji 2. Kolejność wysyłki:

1. klasa rosnąco (0 najpierw);
2. w klasie 0: `KeyRevoked`, potem `KeyGrant`, potem reszta;
3. w obrębie klasy: nowsze `hlc` najpierw;
4. przy remisie: `author`, potem `seq`.

| Klasa | Zawartość | Odpowiednik w opisie systemu |
|---|---|---|
| 0 | unieważnienia i nadania kluczy, potrzeby krytyczne, zlecenia krytyczne, alarmy | potrzeby medyczne i zagrożenie życia, unieważnione klucze |
| 1 | zlecenia, propozycje, odpowiedzi, postęp, potwierdzenia, pozostałe potrzeby | zmiany zleceń i potwierdzenia |
| 2 | utrudnienia | utrudnienia na trasach |
| 3 | punkty i ich dostępność, komunikaty | dostępność punktów pomocy |
| 4 | czat | wiadomości |
| 5 | pozycje pojazdów | (dane pomocnicze) |
| — | mapy i graf | poza dziennikiem: plik pobierany osobno, gdy łącze jest dobre |

Nadania kluczy idą w klasie 0, bo bez nich odbiorca nie zweryfikuje niczego innego od danego autora.

**Wygasanie.** Zdarzenie z `ttl_s > 0` jest wygasłe, gdy `teraz_ms ≥ część czasowa hlc + ttl_s · 1000` (granica wygasa). Wygasłe zdarzenie nie jest wysyłane, nie jest przyjmowane i nie wpływa na projekcję. W MVP urządzenia nie usuwają treści starych zdarzeń (skala demo); numer wygasłego zdarzenia zostaje w zakresach „co mam”.

## 7. Reguły łączenia

| Dane | Reguła | Przykład |
|---|---|---|
| **Zlecenia** (`OrderSet`) | Dla `order_id` wygrywa najwyższa `version`. Autorem jest tylko sztab. | Telefon ma wersję 1 (magazyn W1). Po odmowie przewoźnika przychodzi wersja 2 (magazyn W2). Telefon pokazuje W2, nawet jeśli wersja 1 dotrze później inną drogą. |
| **Kolejka kierowcy** | Kolejkę tworzą wyłącznie `ProposalAnswer{accept}` kierowcy. Zdarzenia sztabu są propozycjami. | Sztab anuluje zlecenie (`OrderSet` CANCELLED + `Proposal` CANCEL). Zlecenie zostaje w kolejce z banerem „Sztab prosi o anulowanie” do chwili, gdy kierowca dotknie „Usuń”. |
| **Dwie akceptacje tego samego zlecenia** (po zdublowaniu) | Wygrywa `ProposalAnswer` z niższym `hlc`; przy remisie niższy `author`. Przegrany dostaje `Proposal` CANCEL. | K2 potwierdza offline o 10:02, K5 o 10:04. Gdy oba zdarzenia dotrą, zlecenie ma K2, a K5 dostaje propozycję anulowania. |
| **Zapotrzebowania** (`NeedReported`) | Tylko dopisywane. Duplikaty po `(author, seq)`. Korekta to nowe zdarzenie z `supersedes_seq`. | To samo zgłoszenie dociera przez mieszkańca i przez kierowcę: serwer ma jeden wpis. |
| **Dostępność punktu** (`SiteStatusSet`) | Dla `site_id` wygrywa wpis z najwyższym `hlc`; dla tego samego autora rozstrzyga `seq`. | Placówka ustawia „brak miejsc” o 9:00, a o 9:30 „otwarte”. Telefon, który dostanie je w odwrotnej kolejności, i tak pokaże „otwarte, sprzed N min”. |
| **Utrudnienia** (`ObstructionObs`) | Dla `edge_id` trzymamy ostatnią obserwację **każdego autora** (według `seq`). Wiarygodność liczymy z niewygasłych obserwacji (rozdz. 06). | Dwóch kierowców zgłasza ten sam most: jeden wpis o wiarygodności 75%. Trzeci zgłasza „przejezdne”: wiarygodność spada do 37%. |
| **Postęp** (`OrderProgress`) | Etapy tylko rosną: odebrano → dostarczono. Cofnięcie jest ignorowane. | Spóźnione „odebrano” po „dostarczono” niczego nie zmienia. |
| **Pozycje** (`PositionBeacon`) | Ostatnia według `seq` autora; krótki TTL. | — |
| **Czat** | Tylko dopisywany, porządek według `hlc`. | — |

Własność wspólna: każda reguła jest przemienna, łączna i idempotentna. Dwa urządzenia z tym samym zbiorem zdarzeń pokazują ten sam stan niezależnie od kolejności ich otrzymania. To jest główna rzecz sprawdzana w testach.

## 8. Magazyn zdarzeń

Ten sam schemat na serwerze i na telefonie:

```sql
CREATE TABLE events (
  author      BLOB    NOT NULL,   -- 8 B
  seq         INTEGER NOT NULL,
  hlc         INTEGER NOT NULL,
  kind        INTEGER NOT NULL,   -- numer pola payload
  class       INTEGER NOT NULL,   -- 0..5; 9 = zakres serwer
  expires_ms  INTEGER NOT NULL,   -- 0 = nigdy
  via         INTEGER NOT NULL,   -- 0 lokalne, 1 serwer, 2 nearby, 3 lan, 4 sim, 5 http (na serwerze: od bramy)
  received_ms INTEGER NOT NULL,
  body        BLOB    NOT NULL,
  sig         BLOB    NOT NULL,
  PRIMARY KEY (author, seq)
);
CREATE TABLE meta (key TEXT PRIMARY KEY, value BLOB);
CREATE TABLE seq_floors (author BLOB PRIMARY KEY, floor INTEGER NOT NULL);  -- tylko serwer, patrz niżej
```

`via` i `received_ms` są lokalne (nie podróżują). Z nich pochodzi oznaczenie źródła w interfejsie: „sprzed 12 min · mesh”.

**Granice numeracji (`seq_floors`, tylko serwer).** `POST /api/demo/reset` czyści dziennik, ale telefony mogą mieć zdarzenia sztabu i kluczy demo ze starej numeracji. Serwer zapamiętuje więc dla każdego takiego autora najwyższy dotychczasowy `seq` (granica tylko rośnie, przeżywa restart): nowe zdarzenia dostają numery powyżej granicy, `Have` serwera podaje `1..=granica` jako obecne (telefon nie odsyła starych zdarzeń), a przychodzące zdarzenia z `seq ≤ granica` są pomijane po cichu, jak duplikaty.

## 9. Kompresja i oszczędzanie transferu

Najtańszy bajt to ten, którego nie wysłano. Warstwy od największego zysku:

| # | Warstwa | Mechanizm | Zysk | Priorytet |
|---|---|---|---|---|
| 1 | Nie wysyłać | Tylko brakujące zdarzenia; wygasłe wcale; trasy liczy odbiorca z własnego grafu; priorytet i identyfikator wynikają z treści; wyjaśnienia jako kody `Why` zamiast zdań | największy | musi |
| 2 | Kontakt bez zmian | Skrót stanu 8 B zamiast pełnego `Have` | ok. 65–120 B zamiast ok. 700 B na kontakt | musi |
| 3 | Zwarty zapis | Protobuf, małe identyfikatory nadawane przez sztab, współrzędne stałoprzecinkowe, wartości domyślne nieprzesyłane | ok. 4× mniej niż JSON | musi |
| 4 | Kompresja paczki | DEFLATE na poziomie 9, bez nagłówka zlib, na całej paczce naraz (powtarzające się identyfikatory autorów, znaczniki pól i górne bajty czasu kompresują się dobrze) | rośnie z rozmiarem paczki | musi |
| 5 | Wspólny słownik | `proto/dict-v1.bin` (do 8 KB): typowe sekwencje pól, nazwy produktów i punktów, częste frazy. Wersja uzgadniana przez `Hello.dict`; obie strony muszą ją znać | pomaga małym paczkom, na których zwykła kompresja nie ma się czego nauczyć | musi |
| 6 | Dane map | Graf i kafle skompresowane; pobierane wyłącznie przy dobrym łączu, nigdy przez mesh | — | jest |
| 7 | Panel | Kompresja odpowiedzi HTTP i WebSocket | mały (sieć lokalna) | powinno |

**Wybór wariantu.** Dla każdej paczki nadawca liczy trzy wersje (`RAW`, `DEFLATE`, `DEFLATE_DICT`) i wysyła najmniejszą. Dane są małe, więc koszt procesora jest pomijalny wobec kosztu radia.

**Format wariantów (decyzja 5.12 po próbie zgodności).** `DEFLATE` to surowy strumień DEFLATE, poziom 9. `DEFLATE_DICT` to standardowy format zlib (RFC 1950) ze słownikiem wstępnym, poziom 9: `dart:io` we Flutterze ignoruje słownik przy surowym formacie, a format zlib ze słownikiem obsługuje natywnie tak samo jak Rust. Kosztuje to ok. 10 B na paczkę (nagłówek i suma kontrolna), więc wariant ze słownikiem nadal wygrywa tam, gdzie daje zysk. Obie strony muszą umieć rozpakować paczkę drugiej (skompresowane bajty nie muszą być identyczne) — sprawdza to wektor `sync_compress.json`.

**Zmierzone (prawdziwie podpisane zdarzenia, przed zmianą formatu słownika):** 30 zdarzeń: 3451 B bez kompresji, 2727 B DEFLATE, 2629 B ze słownikiem; 120 zdarzeń: 13 507 / 9908 / 9802 B. To ok. 24–27% mniej; wcześniejszy szacunek 35–50% był zbyt optymistyczny.

**Czego kompresja nie ruszy.** Podpis Ed25519 to 64 losowe bajty na zdarzenie, czyli ponad połowa krótkiego zgłoszenia. Pojedyncze zgłoszenie potrzeby (ok. 105 B) idzie bez kompresji, bo jest już blisko minimum; tu oszczędność daje zapis i warstwy 1–2. Kompresja pracuje tam, gdzie transfer jest największy: przy pierwszej synchronizacji i po dłuższej przerwie w łączności.

**Kolejny krok (poza MVP, do decyzji człowieka):** podpis głowy łańcucha. Gdyby każde zdarzenie autora obejmowało skrótem poprzednie, jeden podpis uwierzytelniałby cały ciąg i w paczce N zdarzeń jednego autora szedłby 1 podpis zamiast N. Koszt: osobne łańcuchy dla klas priorytetu, obsługa wygasłych ogniw i druga implementacja w Dart. To zmiana kontraktu o wysokim ryzyku w 4 godziny.

**Pomiar zamiast deklaracji.** Każdy raport przeskoku niesie `bytes` (na łączu) i `raw_bytes` (przed kompresją), a serwer liczy odpowiednik w JSON. Widok topologii pokazuje te trzy liczby na żywo. Test porównawczy (rozdz. 10) mierzy trzy paczki wzorcowe: startową scenariusza, nadrabianie po godzinie offline i pojedyncze zgłoszenie. Wyniki trafiają do README, a progi w teście ustawiamy po pierwszym pomiarze, żeby pilnowały regresji. Aktualne liczby: akapit „Zmierzone” wyżej.

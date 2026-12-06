# ARKA — dokumentacja projektu

**Zespół Szyszki:** Mateusz Giermek, Natan Dworok, Przemysław Borczak, Mateusz Lerke

**Hackaton:** BEST Hacking League 2026, kategoria Software, temat „Cyfrowa Tarcza: Systemy Odporne na Kryzys”

---

## W skrócie

**Pomoc w kryzysie zwykle jest. Brakuje informacji.** Po huraganie Maria (Portoryko, 2017) nie działało **95% stacji bazowych**. W porcie stało **ok. 10 000 kontenerów** z żywnością, wodą i lekami, a do pracy wrócił **tylko co piąty kierowca**, bo nie było jak się z nimi skontaktować. Przy blackoucie czy powodzi jest tak samo: szpital nie może zgłosić, czego mu brakuje, sztab nie wie, gdzie jest towar, a kierowca nie dostaje zleceń ani informacji o zalanych ulicach.

**ARKA** to system koordynacji logistyki kryzysowej, który działa **bez internetu i bez sieci komórkowej**. Prowadzi cały proces: od zgłoszenia potrzeby przez szpital do potwierdzonej dostawy.

- **Kto z niego korzysta.** Placówki (szpitale, schroniska, punkty pomocy) zgłaszają potrzeby. Sztab kryzysowy widzi obraz sytuacji i zatwierdza plan dostaw. Firmy przewozowe przyjmują zlecenia, kierowcy realizują dostawy, a magazynierzy prowadzą stany. Mieszkańcy widzą mapę pomocy, a ich telefony przenoszą dane dalej.
- **Telefon po telefonie.** Komunikaty przechodzą między telefonami przez Bluetooth, w trybie samolotowym, także między pojazdami floty (Android ↔ iPhone). Trafiają do serwera sztabu w sieci lokalnej, gdy tylko jeden z telefonów uzyska zasięg.
- **Każdy bajt się liczy.** Każda zmiana to małe zdarzenie. Urządzenia przy spotkaniu wymieniają tylko te, których drugiej stronie brakuje, **najważniejsze najpierw** (np. potrzeby krytyczne przed pozycjami pojazdów). Zgłoszenie potrzeby to **103 B**, **3× mniej** niż w JSON. Dwa telefony bez nowych danych kończą kontakt po **118 B**. **0 B** na trasy: telefon liczy objazdy sam z wbudowanej mapy ulic.
- **Fałszywki nie przejdą.** Każdy komunikat jest podpisany kluczem **Ed25519** autora, a podpis sprawdza każde urządzenie, bez sieci. Fałszywka jest odrzucana i nie idzie dalej. Zgłoszenie zablokowanej drogi zyskuje wiarygodność dopiero po potwierdzeniu przez niezależnych kierowców.
- **Plan w 1,5 sekundy.** Algorytm **ALNS** dobiera magazyn, firmę i pojazd, a każdą decyzję uzasadnia jednym zdaniem. Gdy firma odmówi, przelicza tylko to, co odpadło. Pilność potrzeby rośnie sama z czasem („na ile wystarczy”), a serwer prognozuje, kiedy skończą się zapasy w magazynach.
- **Bezpieczeństwo ludzi i danych.** Kolejka kierowcy zmienia się **wyłącznie po jego „Przyjmij”**. Role nadaje tylko sztab, a klucz skradzionego telefonu można unieważnić. Mieszkaniec nie ma klucza, więc tylko czyta i przenosi dane. Stany magazynów idą wyłącznie bezpośrednio na serwer, nigdy przez mesh.
- **1 dotknięcie** na główną akcję, **3** na zgłoszenie potrzeby. Przy każdej informacji widać, jak jest stara i skąd przyszła.
- **13,5 mln telefonów od pierwszego dnia.** Mesh potrzebuje gęstej sieci urządzeń, dlatego publiczną część ARKI proponujemy jako moduł **mObywatela**. To aplikacja, którą ma już znacząca część społeczeństwa (ok. 13,5 mln użytkowników w październiku 2026 według Ministerstwa Cyfryzacji) i która jest zaufanym źródłem informacji.

**Składniki:** serwer w Rust (planista, ewidencja magazynów, dziennik zdarzeń w SQLite), jedna aplikacja mobilna we Flutterze dla wszystkich ról (Android i iOS) oraz panel webowy w React z trzema aplikacjami: Sztab centralny, Spedycja i monitoring Topologii.

**Technologie:** Rust · Flutter · React · Nearby Connections · Protocol Buffers · Ed25519 · SQLite · OpenStreetMap.

**Uruchomienie:** `SZ_REAL_DRIVERS_ONLY=false docker compose --profile demo up` uruchamia serwer, panel i symulowane telefony; panel jest pod `http://localhost:8080`.

---

## Spis treści

1. [Problem i cel](#1-problem-i-cel)
2. [Zasada działania](#2-zasada-działania)
3. [Budowa systemu](#3-budowa-systemu)
4. [Kluczowe mechanizmy](#4-kluczowe-mechanizmy)
5. [Role i aplikacje](#5-role-i-aplikacje)
6. [Technologie](#6-technologie)
7. [Uruchomienie](#7-uruchomienie)
8. [Testy i pomiary](#8-testy-i-pomiary)
9. [Ograniczenia i dalszy rozwój](#9-ograniczenia-i-dalszy-rozwój)
10. [Dane i licencje](#10-dane-i-licencje)

---

## 1. Problem i cel

Przykłady z ostatnich lat pokazują ten sam wzorzec:

- **Huragan Maria, Portoryko 2017** — 95% stacji bazowych nie działało; w porcie stało ok. 10 000 kontenerów z pomocą, ale tylko co piąty kierowca wrócił do pracy, bo nie było jak się z nimi skontaktować.
- **Blackout na Półwyspie Iberyjskim 2025** — sieci komórkowe przeciążone w ciągu kilku godzin, nie dało się dodzwonić na numer 112, szpitale nie mogły wezwać personelu.
- **Powódź w Nysie 2024** — ewakuację szpitala organizowano telefon po telefonie; informacje o otwartych przychodniach wywieszano na papierowych plakatach.

**Cel ARKI:** utrzymać przepływ informacji o pomocy (potrzeby placówek, stany magazynów, zlecenia przewozu, blokady dróg, dostępność punktów pomocy) wtedy, gdy nie działa ani internet, ani sieć komórkowa, i przeprowadzić cały proces **od zgłoszenia potrzeby do potwierdzonej dostawy**.

Założenia:

- kryzys dotyka regionu, nie całego kraju — sztab może kontaktować się z firmami przewozowymi spoza strefy awarii;
- w strefie bez zasięgu są ludzie z telefonami i jeżdżą pojazdy — to one fizycznie przenoszą dane („przechowaj, przewieź, przekaż”);
- GPS działa bez sieci, więc telefon zna swoją pozycję i może sam liczyć trasę.

---

## 2. Zasada działania

### 2.1 Siedem zasad projektowych

| Zasada | Co oznacza w praktyce |
|---|---|
| **Offline-first** | Każda aplikacja działa w pełni na danych lokalnych. Akcja zapisuje się natychmiast („Zapisane. Wyślemy, gdy pojawi się łączność”); sieć tylko przyspiesza wymianę. |
| **Wszystko jest podpisanym zdarzeniem** | Stan systemu (mapa, kolejki, potrzeby) to wynik złożenia zdarzeń. Synchronizacja, historia i odtwarzanie po restarcie to ten sam mechanizm. |
| **Przekaźnik nie musi być zaufany** | Odbiorca sprawdza podpis autora, a nie ufa telefonowi, który przyniósł dane. |
| **Kolejka kierowcy jest nienaruszalna** | Sztab i planista wysyłają tylko *propozycje*. Kolejka zmienia się dopiero po dotknięciu „Przyjmij”. |
| **Świeżość zawsze widoczna** | Przy każdej informacji jest wiek i źródło, np. „sprzed 12 min · mesh”. |
| **Najważniejsze najpierw** | Przy krótkim kontakcie idą najpierw unieważnienia kluczy i potrzeby krytyczne, na końcu pozycje pojazdów. |
| **Publiczność tylko czyta** | Mieszkaniec nie ma klucza, więc nie może „zatruć” mapy fałszywymi danymi. |

### 2.2 Droga zgłoszenia: od potrzeby do dostawy

```mermaid
sequenceDiagram
  autonumber
  participant P as Placówka (telefon)
  participant M as Telefony w pobliżu
  participant S as Serwer sztabu
  participant H as Sztab (panel)
  participant F as Firma przewozowa (panel)
  participant K as Kierowca (telefon)

  P->>P: „Woda, wystarczy na 2 h” — zdarzenie podpisane, 103 B
  P-->>M: Bluetooth (tryb samolotowy)
  M-->>S: telefon widzący serwer = brama, POST /v1/sync
  S->>S: weryfikacja podpisu, zapis, planista (≤ 1,5 s)
  S-->>H: podpowiedź: magazyn, firma, pojazd + wyjaśnienie
  H->>S: Zatwierdź (1 kliknięcie) → rezerwacja towaru
  S-->>F: oferta z licznikiem czasu
  F->>S: Odrzuć / brak odpowiedzi → przeliczenie tylko tego zlecenia
  S-->>F: oferta dla kolejnej firmy → Akceptuj
  S-->>K: propozycja (przez serwer albo mesh)
  K->>K: „Przyjmij” → dopiero teraz w kolejce; trasa z lokalnego grafu
  K-->>S: Odebrano, Dostarczono
  P->>P: Potwierdzenie odbioru
  P-->>S: meshem albo przez bramę → zlecenie zamknięte
```

Ten sam mechanizm działa w drugą stronę: zmiana statusu punktu pomocy, nowe utrudnienie na drodze czy komunikat sztabu rozchodzą się meshem do wszystkich telefonów.

### 2.3 Kierowca w strefie bez zasięgu

Gdy kierowca wjeżdża w martwą strefę, sztab traci z nim kontakt, ale zna jego trasę i miejsce ostatniego kontaktu (panel pokazuje **szacowaną pozycję** na trasie z okręgiem niepewności). Nowe informacje (np. zamknięty most) docierają do kierowcy przez telefony innych pojazdów i ludzi, które go mijają; odpowiedź kierowcy wraca tą samą drogą do pierwszego telefonu z łącznością — zawsze z oznaczeniem wieku.

### 2.4 Warunek skuteczności: gęsta sieć urządzeń — moduł mObywatela

Mesh przenosi dane tylko wtedy, gdy telefony z aplikacją są blisko siebie: zasięg Bluetooth to kilkadziesiąt metrów, więc każdy przeskok potrzebuje kolejnego urządzenia w pobliżu. **Do poprawnego działania system wymaga więc obecności na bardzo dużej liczbie urządzeń, gęsto rozmieszczonych w terenie.** Nie można zakładać, że tylu ludzi samodzielnie pobierze nową aplikację — tym bardziej że w czasie kryzysu, bez internetu, nie da się jej już pobrać.

Dlatego proponujemy, żeby publiczna część ARKI (mapa pomocy dla mieszkańców i tryb placówki) była **jednym z modułów aplikacji mObywatel**:

- **Zasięg od pierwszego dnia.** mObywatela ma zainstalowanego znacząca część społeczeństwa (według Ministerstwa Cyfryzacji ok. 13,5 mln użytkowników w październiku 2026, [źródło](https://www.tabletowo.pl/mobywatel-nowe-funkcje-zapowiedz-10-2026/)). Problem pustej sieci znika — telefony, które ludzie już noszą, stają się przekaźnikami.
- **Zaufane i wiarygodne źródło.** Komunikat w aplikacji państwowej jest bardziej wiarygodny niż informacja z nieznanej aplikacji czy mediów społecznościowych, co ogranicza plotki i panikę. Podpisy sztabu sprawiają, że tej wiarygodności nie da się podrobić.
- **Gotowość przed kryzysem.** Moduł jest na telefonie, zanim kryzys nastąpi; przy ostrzeżeniu RCB albo ogłoszeniu sytuacji kryzysowej może pobrać świeże dane regionu i włączyć przekazywanie w meshu.
- **Prywatność i bateria.** Udział w meshu nie ujawnia tożsamości ani lokalizacji użytkownika; telefon przenosi tylko podpisane komunikaty systemu, a w trybach normalnym i oszczędnym synchronizuje się w krótkich oknach (4.5).

Role służbowe (sztab, firmy przewozowe) korzystają z panelu webowego, a kierowcy docelowo z osobnej aplikacji floty budowanej z tego samego kodu. W prototypie wszystkie role mobilne są w jednej samodzielnej aplikacji — integracja z mObywatelem nie wymaga zmian w protokole i jest propozycją wdrożeniową, a nie warunkiem działania systemu.

---

## 3. Budowa systemu

### 3.1 Architektura

```mermaid
flowchart LR
  subgraph Teren["Teren — bez infrastruktury"]
    P["Placówka"]
    M["Mieszkaniec<br/>(tylko czyta i przenosi)"]
    K["Kierowca"]
    W["Magazynier"]
  end
  subgraph Sztab["Sztab — laptop / Raspberry Pi, sieć lokalna"]
    S["sz-server (Rust)"]
    DB[("SQLite<br/>dziennik zdarzeń")]
    PL["Planista ALNS"]
    RT["Routing po grafie OSM"]
    UI["Panel web:<br/>Sztab · Spedycja · Topologia"]
  end
  P <-- "Bluetooth" --> M
  M <-- "Bluetooth" --> K
  K <-- "POST /v1/sync (brama)" --> S
  W -- "bezpośrednio, nigdy przez mesh" --> S
  S --- DB
  S --- PL
  S --- RT
  UI <-- "JSON + WebSocket" --> S
```

| Komponent | Odpowiada za | Czego nie robi |
|---|---|---|
| **Aplikacja mobilna** (Flutter) | lokalny dziennik zdarzeń, podpisywanie własnych i weryfikacja cudzych zdarzeń, mesh i synchronizacja z serwerem, widoki ról, trasy i objazdy z lokalnego grafu | nie planuje przydziałów, nie zna stanów magazynów |
| **Serwer `sz-server`** (Rust) | jedyne źródło prawdy dla zleceń; dziennik; projekcja stanu; planista; cykl ofert dla firm; ewidencja magazynów; API panelu; punkt synchronizacji dla bram; podaje panel i dane map | nie łączy się z żadną usługą zewnętrzną |
| **Panel web** (React) | trzy osobne aplikacje dla trzech grup użytkowników | nie trzyma kluczy, nic nie liczy sam |
| **Symulator `sz-sim`** (Rust) | udaje telefony tym samym kodem i protokołem; scenariusz demo, testy end-to-end, wstrzykiwanie fałszywek, pomiar transferu | nie jest częścią produkcyjną |

**Brama nie jest osobnym urządzeniem.** Każdy telefon, który w danej chwili widzi serwer (np. kierowca wjeżdżający do bazy), wysyła mu wszystko, co zebrał z meshu, i zabiera nowe dane do rozniesienia.

### 3.2 Wspólna logika w dwóch językach

Rdzeń istnieje w Rust (serwer) i w Dart (telefon). Zgodność co do bajta pilnują **wektory testowe** generowane przez Rust i odtwarzane przez Dart (`testdata/vectors/`).

| Warstwa | Rust | Dart |
|---|---|---|
| Zdarzenia, podpisy, zegar, zaufanie, priorytety | `server/crates/core` | `mobile/lib/core/` |
| Zakresy „co mam”, magazyn zdarzeń, sesja synchronizacji, kompresja | `server/crates/sync` | `mobile/lib/core/` |
| Projekcja stanu | `server/crates/domain` | `mobile/lib/domain/` |
| Routing po grafie | `server/crates/routing` (Dijkstra) | `mobile/lib/routing/` (A*) |
| Planista | `server/crates/planner` | — |

### 3.3 Struktura repozytorium

```
proto/sztafeta.proto     wspólny schemat zdarzeń i protokołu (Protocol Buffers)
proto/dict-v1.bin        wspólny słownik kompresji
server/crates/           core · sync · domain · routing · planner · server · sim · tools
mobile/                  aplikacja Flutter (lib/: core, domain, transport, routing, map, features, ui, app)
web/                     panel React (apps/: sztab, spedycja, topologia; src/: api, store, map, ui, views)
data/                    scenariusz Warszawy, graf drogowy, kafle mapy, czcionki i ikony map
testdata/vectors/        wektory zgodności Rust ↔ Dart
tests/e2e/               scenariusz end-to-end na symulatorze
scripts/                 uruchamianie pokazu, dane demo, testy, budowanie danych map
docker/, docker-compose.yml   kontenery
docs/spec/               szczegółowa specyfikacja techniczna
```

W kodzie występuje robocza nazwa `sztafeta` (np. pakiet `sztafeta.v1`, aplikacja `pl.sztafeta`) — to ten sam system.

---

## 4. Kluczowe mechanizmy

### 4.1 Zdarzenie podpisane

Każda zmiana stanu to zdarzenie w formacie Protocol Buffers:

```proto
message SignedEvent { bytes body = 1; bytes sig = 2; }   // podpis Ed25519 nad surowymi bajtami body
message EventBody {
  bytes   author = 1;  // 8 B skrótu klucza publicznego autora
  uint64  seq    = 2;  // numer w dzienniku autora (1, 2, 3…)
  fixed64 hlc    = 3;  // zegar hybrydowy: czas w ms + licznik
  uint32  ttl_s  = 4;  // czas ważności (0 = bez wygasania)
  oneof payload { NeedReported need = 14; OrderSet order = 15; ObstructionObs obstruction = 21; /* … */ }
}
```

- **Tożsamość** zdarzenia to para `(autor, numer)`. Kopia, która dotrze inną drogą, jest rozpoznawana i pomijana.
- **Podpis** obejmuje dokładnie te bajty, które przyszły — nikt ich nie serializuje ponownie, więc nie trzeba kanonicznego formatu.
- **Typy zdarzeń** obejmują m.in.: nadanie i unieważnienie klucza, punkt pomocy i jego status, zgłoszenie potrzeby, zlecenie, propozycję dla kierowcy i odpowiedź, postęp dostawy, potwierdzenie odbioru, obserwację utrudnienia, komunikat sztabu, czat, pozycję pojazdu, stan magazynu, oferty dla firm.
- **Zegar hybrydowy (HLC)** porządkuje zdarzenia mimo rozjechanych zegarów telefonów; zdarzenie „z dalekiej przyszłości” (> 5 min) nie przestawia lokalnego zegara. Wiek informacji w interfejsie liczy się z części czasowej HLC.

**Weryfikacja przy przyjęciu** (na telefonie i na serwerze, w tej kolejności): poprawny format → znany autor → poprawny podpis → klucz nieunieważniony → autor ma rolę uprawnioną do tego typu zdarzenia → właściwy zakres (np. stan magazynu nie może przyjść meshem) → niewygasłe → nie duplikat. Odrzucone zdarzenie nie jest zapisywane, wyświetlane ani przekazywane dalej, a licznik odrzuceń (według przyczyny) widać w aplikacji i w panelu Topologia.

### 4.2 Role i zaufanie

- **Korzeń zaufania** to klucz publiczny sztabu wgrany w aplikację — podpisy sprawdza się offline.
- **Rolę nadaje wyłącznie sztab** zdarzeniem `KeyGrant` (klucz publiczny urządzenia + rola + podmiot, np. „kierowca, pojazd K3”). Urządzenie generuje parę kluczy samo; klucz prywatny nigdy go nie opuszcza. Rejestracja: telefon pokazuje kod (np. `7F3A-91C2`), sztab w panelu wybiera rolę i „Nadaj”.
- **Bez nadania telefon jest mieszkańcem** — czyta i przenosi dane, nie może nic napisać. W aplikacji nie ma przełącznika ról.
- **Uprawnienia są sprawdzane przez odbiorcę:** placówka może zgłaszać potrzeby i zmieniać status tylko własnego punktu, kierowca potwierdza tylko propozycje dla swojego pojazdu, magazynier wpisuje stany tylko swojego magazynu.
- **Unieważnienie klucza** (np. po kradzieży telefonu) ma najwyższy priorytet w meshu; zdarzenia tego autora po wskazanym numerze są odrzucane.

**Trzy zakresy zdarzeń** chronią dane wrażliwe:

| Zakres | Którędy podróżuje | Przykłady |
|---|---|---|
| mesh | telefon ↔ telefon ↔ serwer | potrzeby, zlecenia, statusy punktów, utrudnienia, komunikaty |
| bezpośredni | tylko z telefonu autora prosto na serwer | stany magazynów (nie mogą leżeć na cudzych telefonach) |
| serwer | nie opuszcza serwera | oferty dla firm, dostępność floty |

### 4.3 Synchronizacja i oszczędzanie transferu

Sesja między dwoma urządzeniami (symetryczna, niezależna od transportu):

1. Obie strony wysyłają `Hello` z **8-bajtowym skrótem stanu**.
2. Skróty równe → stany identyczne → `Done`, koniec. Cały kontakt: **ok. 118 B**.
3. W przeciwnym razie strony wymieniają zwarty opis „co mam” (zakresy numerów zdarzeń dla każdego autora; pomijany, jeśli rozmówca pamięta stan z poprzedniego kontaktu).
4. Każda strona wysyła tylko brakujące, niewygasłe zdarzenia, **w kolejności priorytetów**, w paczkach do 16 KB.
5. Odbiorca weryfikuje każde zdarzenie osobno. **Zerwanie połączenia w dowolnej chwili niczego nie psuje** — to, co doszło, jest ważne, reszta pójdzie przy następnym kontakcie.

Z serwerem telefon rozmawia tym samym protokołem, zwiniętym do jednego żądania `POST /v1/sync` (zbieżność w najwyżej dwóch rundach).

Warstwy oszczędzania transferu, od największego zysku:

| Warstwa | Mechanizm |
|---|---|
| Nie wysyłać | tylko brakujące zdarzenia; wygasłe wcale; trasy liczy odbiorca; wyjaśnienia planisty jako kody (kilka bajtów), a zdanie składa telefon z lokalnych szablonów |
| Kontakt bez zmian | 8-bajtowy skrót zamiast pełnego opisu stanu |
| Zwarty zapis | Protocol Buffers, małe identyfikatory nadawane przez sztab, współrzędne stałoprzecinkowe |
| Kompresja | DEFLATE poziom 9; wariant ze **wspólnym słownikiem** (`proto/dict-v1.bin`) dla małych paczek; nadawca wybiera najmniejszy z trzech wariantów |
| Mapy | graf i kafle są wbudowane w aplikację — nigdy nie idą przez mesh |

### 4.4 Priorytety transmisji

| Klasa | Zawartość |
|---|---|
| 0 | unieważnienia i nadania kluczy, potrzeby krytyczne (zagrożenie życia albo zapas ≤ 2 h), zlecenia krytyczne, alarmy |
| 1 | zlecenia, propozycje, odpowiedzi kierowców, postęp, potwierdzenia, pozostałe potrzeby, stany magazynów |
| 2 | utrudnienia na drogach |
| 3 | punkty pomocy i ich dostępność, komunikaty |
| 4 | czat |
| 5 | pozycje pojazdów |

W obrębie klasy nowsze zdarzenia idą pierwsze. Lokalne zdarzenie klasy 0 lub 1 natychmiast otwiera okno synchronizacji.

### 4.5 Łączność: mesh, brama, energia

| Kanał | Zastosowanie |
|---|---|
| **Nearby Connections** (Bluetooth / BLE, strategia P2P_CLUSTER) | mesh telefon–telefon w trybie samolotowym; działa między Androidami oraz między iPhone'em i Androidem (na iOS przez bibliotekę Google Nearby w Swift) |
| **Transport LAN** (rozgłoszenie UDP, port 47474 + TCP) | ten sam protokół w sieci lokalnej; testy bez telefonów, wersja na Windows |
| **HTTP do serwera** (`POST /v1/sync`) | telefon, który widzi serwer, staje się bramą |

Połączenia mesh są przyjmowane automatycznie — bezpieczeństwo zapewniają podpisy zdarzeń, nie łącze. Na Androidzie przekazywanie działa też w tle (usługa pierwszoplanowa z powiadomieniem).

**Tryby energii:**

| Tryb | Mesh | Serwer | GPS |
|---|---|---|---|
| demo | ciągle | co 3 s | co 2 s w trakcie zlecenia |
| normalny | okno 15 s co 60 s | co 30 s | tylko przy aktywnym zleceniu |
| oszczędny (bateria < 20%, powrót przy ≥ 25% lub ładowaniu) | okno 10 s co 5 min | co 2 min | tylko w trakcie zlecenia, rzadziej |

### 4.6 Rozwiązywanie konfliktów

Każda reguła jest przemienna, łączna i idempotentna: **dwa urządzenia z tym samym zbiorem zdarzeń pokazują ten sam stan niezależnie od kolejności ich otrzymania**.

| Dane | Reguła |
|---|---|
| Zlecenie | wygrywa najwyższa wersja (autorem jest tylko sztab) |
| Kolejka kierowcy | tworzą ją wyłącznie akceptacje kierowcy; zdarzenia sztabu są propozycjami (także anulowanie) |
| Dwie akceptacje tego samego zlecenia (po zdublowaniu) | wygrywa wcześniejsza; drugi kierowca dostaje propozycję anulowania |
| Zgłoszenie potrzeby | tylko dopisywane; korekta to nowe zdarzenie wskazujące poprzednie |
| Status punktu pomocy | wygrywa najnowszy wpis |
| Utrudnienie | ostatnia obserwacja każdego autora; wiarygodność z niezależnych obserwacji (4.9) |
| Postęp dostawy | etapy tylko rosną (odebrano → dostarczono); spóźnione „odebrano” niczego nie cofa |

### 4.7 Planista i cykl ofert

**Pilność** wynika z odpowiedzi placówki „na ile wystarczy”: termin = czas zgłoszenia + zapas. Klasa (krytyczna ≤ 2 h lub zagrożenie życia, wysoka ≤ 6 h, normalna ≤ 24 h, niska) jest liczona na bieżąco, więc **rośnie z upływem czasu bez żadnego transferu**.

**Planista** (`server/crates/planner`) to czysta, deterministyczna biblioteka rozwiązująca problem tras z odbiorem i dostawą:

- **Wejście:** pojazdy (pojemność, pozycja, zamrożone przystanki), zlecenia (produkt, ilość, cel, termin, waga pilności), dostępny towar w magazynach, macierz czasów przejazdu z grafu (bez zablokowanych odcinków).
- **Ograniczenia:** pojemność pojazdu, odbiór przed dostawą w tym samym pojeździe, nie więcej towaru, niż jest dostępne, zamrożone zlecenia zostają na miejscu.
- **Cel:** minimalizacja spóźnień ważonych pilnością, czasu dostaw i jazdy, nieprzydzielonych zleceń oraz **kar za zmianę planu** (zmiana pojazdu, jeszcze większa za zmianę firmy).
- **Algorytm ALNS:** rozwiązanie zachłanne jako gwarantowane minimum, potem pętla „usuń część zleceń – wstaw z powrotem” (operatory losowy i „najgorszy” / zachłanny i regret-2) z akceptacją przez symulowane wyżarzanie i adaptacją wag operatorów; limit 1,5 s.
- **Wyjaśnienie** przy każdym przydziale, np. „K3 (SpedPol): dostawa o 12 min szybciej niż K5, wolne 4 j.ł., zlecenie krytyczne” albo „TransMaz odmówił; zaakceptowane trasy bez zmian”.

**Przeliczanie przyrostowe:** zlecenia zaakceptowane przez firmy i kierowców są zamrożone — gwarancja sprawdzana testami: zamrożone zlecenie zachowuje pojazd, magazyn i kolejność przystanków. Planista nigdy sam nie wysyła zdarzeń; robi to człowiek (zatwierdzenie) albo jawnie włączona reguła automatycznej ponownej oferty.

```mermaid
stateDiagram-v2
  [*] --> nieprzydzielone
  nieprzydzielone --> oferta: sztab zatwierdza
  oferta --> czeka_na_kierowcę: firma akceptuje
  oferta --> nieprzydzielone: odmowa / brak odpowiedzi (firma wykluczona)
  czeka_na_kierowcę --> potwierdzone: kierowca „Przyjmij”
  czeka_na_kierowcę --> nieprzydzielone: kierowca odrzuca (pojazd wykluczony)
  potwierdzone --> odebrane
  odebrane --> dostarczone
  dostarczone --> zamknięte: placówka potwierdza odbiór
```

Gdy kierowca długo nie odpowiada, sztab może **zdublować** zlecenie u innego pojazdu; gdy obaj przyjmą, wygrywa wcześniejsza akceptacja.

### 4.8 Ewidencja magazynów i prognoza wyczerpania

- Magazynier wpisuje stany w aplikacji (+/−, inwentaryzacja); zdarzenia idą tylko bezpośrednio na serwer.
- Serwer wie: ile jest, ile **zarezerwowane** (zlecenia w toku), ile **dostępne**, gdzie jest najbliżej celu. Rezerwacje nie są osobnymi zapisami — wynikają ze stanu zleceń, więc nie mogą się rozjechać.
- „Odebrano” u kierowcy automatycznie zmniejsza stan magazynu; dostarczone przesunięcie zwiększa stan magazynu docelowego.
- **Prognoza:** tempo wydań z ostatniej godziny i planowanych odbiorów → czas do wyczerpania i alert, np. „W2: woda skończy się za ok. 9 h. Najbliższy zapas: W5 (14 min)” z przyciskiem **Zleć przesunięcie**.
- Trzy drogi do zlecenia przewozu: z potrzeby placówki (planista), ręcznie („Zleć przewóz”: produkt, ilość, cel → lista magazynów z towarem), z alertu prognozy (przesunięcie między magazynami).

### 4.9 Trasy, utrudnienia i odsiewanie fałszywych alarmów

- **Graf drogowy Warszawy z OpenStreetMap** (`data/graph/warszawa.szg`, ok. 1 MB, własny format binarny) jest w każdym telefonie i na serwerze. Telefon liczy trasę i objazd **offline** (A*), serwer liczy macierz czasów dla planisty (Dijkstra) — oba tym samym wzorem, sprawdzanym wektorami testowymi.
- **Zgłoszenie utrudnienia jednym dotknięciem:** pozycja GPS przyciągana do najbliższego odcinka drogi; przez 5 s można doprecyzować rodzaj (zalane, most, wypadek, zator).
- **Wiarygodność** liczona z niezależnych obserwacji **różnych podpisanych autorów** (kierowca 0,5, spedytor 0,6, sztab 1,0), a zgłoszenia „przejezdne” ją obniżają:

  `c = (1 − Π(1 − tᵢ) po „nieprzejezdne”) · Π(1 − tⱼ) po „przejezdne”`

  | Sytuacja | c | Poziom |
  |---|---|---|
  | 1 kierowca | 0,50 | niepotwierdzone — już proponuje objazd |
  | 2 kierowców | 0,75 | prawdopodobne |
  | 3 kierowców albo sztab | ≥ 0,875 | potwierdzone |
  | 2 kierowców + 1 „przejezdne” | 0,375 | nie blokuje tras |

  Jeden autor to jeden głos, a pisać mogą tylko zweryfikowane klucze — to jest mechanizm odsiewania fałszywych alarmów i duplikatów. Obserwacje wygasają (2 h; w trybie demo 10 min), więc nieaktualne blokady znikają same. Kierowca w pobliżu utrudnienia dostaje pytanie „Nadal nieprzejezdne?”.
- **Objazd jest propozycją:** „Objazd: +4 min, omija most Śląsko-Dąbrowski (zgłoszenie 2 kierowców, sprzed 3 min)” → **Jadę objazdem** / **Zostaję**. Serwer po zmianie blokad przelicza plan; zamrożone przydziały zostają, zmieniają się tylko czasy.

### 4.10 Mapy offline

- Podkład wektorowy **PMTiles** (Protomaps, cała Warszawa z okolicami) w jednym pliku, wbudowany w aplikację i podawany panelowi przez serwer — bez serwera kafli i bez internetu (czcionki i ikony też lokalnie).
- W aplikacji dodatkowo **mapa schematyczna rysowana z grafu** — zapasowy podkład, gdy nie da się wczytać kafli.

---

## 5. Role i aplikacje

### 5.1 Role

| Rola | Aplikacja | Najważniejsza akcja | Dotknięcia |
|---|---|---|---|
| **Sztab** | panel Sztab centralny | zatwierdzenie podpowiedzi planu; „Zleć przewóz” | 1–3 |
| **Spedytor** (firma przewozowa) | panel Spedycja | akceptacja albo odrzucenie oferty | 1 |
| **Kierowca** | mobilna | przyjęcie propozycji; zgłoszenie utrudnienia; odebrano / dostarczono | 1 |
| **Placówka** (szpital, schronienie, punkt pomocy) | mobilna | zmiana statusu (1); zgłoszenie potrzeby (3) | 1–3 |
| **Magazynier** | mobilna | wpisanie stanu magazynu | 1–2 |
| **Mieszkaniec** | mobilna | tylko czyta; telefon przenosi dane | 0 |

### 5.2 Aplikacja mobilna (Flutter)

Jedna aplikacja; widok zależy od roli nadanej przez sztab. Po instalacji otwiera się jako mieszkaniec z mapą pomocy. Na starcie prosi o uprawnienia jednym przyciskiem „Włącz łączność awaryjną”.

| Rola | Ekrany |
|---|---|
| Kierowca | **Kolejka** (bieżące zadanie z odliczaniem, baner propozycji z wyjaśnieniem, Przyjmij / Odrzuć, Odebrano / Dostarczono, stały przycisk „Zgłoś utrudnienie”); **Mapa** (trasa, punkty, utrudnienia z wiarygodnością, baner objazdu); szczegóły zadania |
| Placówka | **Moja placówka** (cztery duże przyciski statusu, liczba wolnych miejsc, „czego brakuje”); **Zgłoś potrzebę** (produkt → ilość i „na ile wystarczy” → zagrożenie życia → Wyślij); **Moje zgłoszenia** (oś stanu z wiekiem i źródłem każdego kroku, przewidywana godzina dostawy, „Potwierdź odbiór”) |
| Magazynier | **Mój magazyn** (stan, zarezerwowane, dostępne, czy stan dotarł do sztabu); inwentaryzacja; **Do wydania** |
| Mieszkaniec | **Mapa pomocy** (filtry: woda, szpital, schronienie, punkt pomocy; lista „najbliżej mnie”); szczegóły punktu; **komunikaty sztabu**; **„Twój telefon pomaga”** (ile komunikatów przekazał, urządzenia w pobliżu, odrzucone fałszywki) |
| Wszyscy | **Łączność**: stan radia (tryb samolotowy, Bluetooth), urządzenia w pobliżu, ostatni kontakt z serwerem, zdarzenia do wysłania, bajty (na łączu / przed kompresją / jako JSON), odrzucone komunikaty, tryb energii, motyw (systemowy / ciemny / jasny) |

Warstwy kodu: `core` (protokół, podpisy, magazyn) → `domain` (projekcja na modele widoków) → `contracts` (interfejs dla ekranów) → `features` / `ui` (ekrany i komponenty); obok `transport` (Nearby, LAN, serwer, harmonogram), `routing`, `map`. Dane lokalne w SQLite — ta sama tabela zdarzeń co na serwerze.

### 5.3 Panel web (React)

Trzy osobne aplikacje podawane przez ten sam serwer, każda na własnym porcie:

| Aplikacja | Adres | Zawartość |
|---|---|---|
| **Sztab centralny** | `:8080` | lista potrzeb posortowana po pilności z odliczaniem „zostało 1 h 40 min”; mapa (punkty, pojazdy z czasem od kontaktu i szacowaną pozycją, trasy planu, utrudnienia); **podpowiedź planu** z wyjaśnieniami i przyciskiem Zatwierdź; zlecenia w toku jako oś stanu (Zdubluj, Anuluj); magazyny z prognozą; nadawanie ról urządzeniom; statusy punktów, komunikaty do mieszkańców, unieważnianie kluczy; kanał zdarzeń |
| **Spedycja** | `:8081` | karty ofert z paskiem odliczania (Akceptuj / Odrzuć); flota (kolejki, czas od kontaktu, dostępność w puli); mapa |
| **Topologia** (na projektor) | `:8082` | animacja przeskoków zdarzeń między urządzeniami z rozmiarem w bajtach; fałszywki odbijające się na czerwono; liczniki: bajty na łączu, przed kompresją, jako JSON, liczba kontaktów zakończonych samym skrótem |

Panel dostaje pełny stan przez WebSocket. Po utracie serwera pokazuje baner „Brak połączenia z serwerem — dane sprzed N min”, blokuje polecenia i trzyma ostatni stan lokalnie.

### 5.4 Interfejs

- Ciemny motyw domyślnie (czytelność w nocy, mniejszy pobór na ekranach OLED), jasny do wyboru.
- Jedna czcionka (Inter), jeden kolor akcentu, płaskie powierzchnie; ruch tylko tam, gdzie niesie informację.
- Pilność zawsze kolorem **i** ikoną **i** słowem — kolor nigdy nie jest jedynym nośnikiem.
- Główna akcja ekranu w jednym dotknięciu, zawsze w tym samym miejscu; przy każdej informacji wiek i źródło.

---

## 6. Technologie

| Technologia | Do czego | Dlaczego |
|---|---|---|
| **Rust** (tokio, axum) | serwer, planista, routing, symulator | jeden plik wykonywalny bez zależności (laptop, Raspberry Pi); typy pilnują kontraktów między modułami; szybki, deterministyczny ALNS |
| **SQLite** (tryb WAL) | dziennik zdarzeń na serwerze i telefonie | zero usług zewnętrznych; stan odtwarzany z dziennika po restarcie |
| **Protocol Buffers** (proto3) | format zdarzeń i ramek protokołu | ok. 3× mniej niż JSON; podpis nad surowymi bajtami |
| **Ed25519** (`ed25519-dalek`, `cryptography`) | podpisy zdarzeń | podpis 64 B, weryfikacja offline |
| **DEFLATE + słownik** (`flate2`, `dart:io` zlib) | kompresja paczek | mniejszy transfer przy nadrabianiu zaległości |
| **Flutter** (Android, iOS, Windows) | aplikacja mobilna | jeden kod dla wszystkich ról i platform |
| **Nearby Connections** | mesh w trybie samolotowym | Bluetooth / BLE bez żadnej infrastruktury, także iPhone ↔ Android |
| **OpenStreetMap → własny graf** | trasy i objazdy offline | telefon reaguje na nową blokadę bez serwera |
| **PMTiles** (Protomaps), MapLibre GL JS, flutter_map | mapy | jeden plik, bez serwera kafli |
| **React 19 + TypeScript + Vite**, Tailwind 4, zustand | panel web | cienki klient na WebSocket; podawany przez ten sam serwer |
| **Docker Compose** | uruchamianie, testy, budowanie APK i danych | odtwarzalność jedną komendą |

Pełna lista bibliotek z licencjami: `server/Cargo.toml`, `web/package.json`, `mobile/pubspec.yaml` (wszystkie na licencjach otwartych: MIT, Apache-2.0, BSD, ISC, OFL).

---

## 7. Uruchomienie

Wymagany jest tylko **Docker** (na Windows: Docker Desktop).

| Cel | Komenda |
|---|---|
| Cały system bez sprzętu: serwer, panel i symulowane telefony w pętli | `SZ_REAL_DRIVERS_ONLY=false docker compose --profile demo up` |
| Sam serwer z panelem (do pracy z prawdziwymi telefonami) | `docker compose up` |
| Natywnie, bez Dockera (Rust + zbudowany panel) | `cd server && cargo run -p sz-server -- --data ../data --web ../web/dist` |
| Wczytanie danych pokazu (potrzeby, pozycje, utrudnienia, stany magazynów) | `scripts/dane.sh` (Windows: `scripts\dane.ps1`) |
| Czysty start (usuwa dziennik) | `docker compose down -v` |

W PowerShell zmienną ustawia się osobno: `$env:SZ_REAL_DRIVERS_ONLY="false"; docker compose --profile demo up`. Skróty czekające na gotowość serwera i wypisujące adresy IP: `scripts/demo.sh` / `scripts/demo.ps1`.

**Adresy:** Sztab centralny `http://localhost:8080`, Spedycja `http://localhost:8081`, Topologia `http://localhost:8082`.

**Zlecenia tylko dla prawdziwych kierowców.** `docker compose up` domyślnie kieruje zlecenia tylko do pojazdów, którym sztab nadał kierowcę na prawdziwym telefonie. Symulator jeździ kierowcami demo, dlatego przy profilu `demo` ustawia się `SZ_REAL_DRIVERS_ONLY=false`.

**Telefony** łączą się z serwerem pod adresem laptopa w sieci lokalnej (`http://<IP laptopa>:8080`); zapora musi przepuszczać port 8080. Rolę telefonowi nadaje sztab w panelu (kod widoczny na ekranie telefonu); w trybie demo dostępna jest też aktywacja gotowych tożsamości ze scenariusza.

**Budowanie aplikacji mobilnej:**

| Platforma | Komenda | Wynik |
|---|---|---|
| Android, w kontenerze | `docker compose --profile tools run --rm apk` | `dist/sztafeta.apk` |
| Android, natywnie (Flutter 3.35.6) | `cd mobile && flutter build apk --release` | `mobile/build/app/outputs/flutter-apk/app-release.apk` |
| iOS (Mac z Xcode, iOS ≥ 15) | `cd mobile && flutter run -d <urządzenie>` | — |

**Zapis i przywrócenie stanu:** `scripts/stan.sh zapisz` zapisuje migawkę całego stanu serwera (z rolami telefonów), `scripts/stan.sh przywroc <plik>` przywraca ją dokładnie.

**Pokaz.** Scenariusz obejmuje centrum Warszawy: 3 szpitale, 2 punkty pomocy, schronienie, 2 punkty poboru wody, 3 magazyny, 3 firmy przewozowe i 6 pojazdów. Typowy przebieg: telefony przechodzą w tryb samolotowy → placówka zgłasza potrzebę, a Topologia pokazuje przeskoki z liczbą bajtów → sztab zatwierdza podpowiedź → firma odrzuca ofertę, system w kilka sekund daje nowy przydział z wyjaśnieniem → kierowca przyjmuje zadanie → blokada mostu i objazd na telefonie → wstrzyknięta fałszywka zostaje odrzucona → dostawa, potwierdzenie i nowy status na telefonie mieszkańca.

---

## 8. Testy i pomiary

Wszystkie poniższe zestawy przechodzą.

| Zestaw | Komenda (kontener) | Natywnie | Co sprawdza |
|---|---|---|---|
| Rust | `docker compose --profile test run --rm test-rust` | `cd server && cargo test --workspace` | rdzeń (podpisy, zegar, zaufanie), synchronizacja i kompresja, reguły łączenia i niezależność od kolejności zdarzeń, rezerwacje magazynowe, routing na grafie Warszawy, planista (w tym gwarancja zamrożenia), API serwera, restart |
| Panel | `docker compose --profile test run --rm test-web` | `cd web && npm test` | typy, budowanie, widoki, magazyn stanu, kontrast kolorów, testy integracyjne z serwerem |
| Aplikacja | `docker compose --profile test run --rm test-mobile` | `cd mobile && flutter analyze && flutter test` | rdzeń Dart, projekcja, objazdy, ekrany ról, mapa, silnik synchronizacji |
| Zgodność Rust ↔ Dart | (w testach aplikacji) | — | `testdata/vectors/`: klucze, zdarzenia, odrzucenia, kolejność, zakresy, kompresja, czasy przejazdu — Dart musi odtworzyć wyniki Rusta co do bajta |
| End-to-end | `scripts/test.sh e2e` (`scripts\test.ps1 -OnlyE2E`) | `tests/e2e/run.sh` | 14 kroków pełnego scenariusza na symulatorze, w tym fałszywki, odmowa firmy, blokada mostu i **restart serwera** z porównaniem stanu |

Wszystko naraz: `scripts/test.sh` / `scripts\test.ps1`.

**Pomiar transferu** (`sz-sim measure`, w bajtach):

| Paczka | Zdarzeń | Na łączu | Przed kompresją | Jako JSON | Oszczędność vs JSON |
|---|---|---|---|---|---|
| Pierwsza synchronizacja pustego telefonu | 29 | 2959 | 4396 | 9442 | 68,7% |
| Nadrabianie po godzinie offline | 60 | 5202 | 6820 | 17 236 | 69,8% |
| Pojedyncze zgłoszenie potrzeby | 1 | 103 | 103 | 306 | 66,3% |
| Kontakt bez zmian (w obie strony) | — | 118 | — | — | — |

Podpis Ed25519 (64 B) to ponad połowa pojedynczego zgłoszenia i nie da się go skompresować — dlatego oszczędzamy na wszystkim innym, a kompresja pracuje tam, gdzie danych jest najwięcej (pierwsza synchronizacja, nadrabianie).

---

## 9. Ograniczenia i dalszy rozwój

**Uproszczenia prototypu:**

- SMS i radia LoRa nie są zaimplementowane — to kanały docelowe; prototyp używa Bluetooth / BLE, sieci lokalnej i HTTP.
- Zlecenia i propozycje idą meshem jawnie — szyfrowanie dla adresatów jest zaprojektowane, ale niezaimplementowane (stany magazynów i oferty i tak nie opuszczają serwera).
- Klucze demo są wyprowadzane ze wspólnej frazy scenariusza; aktywacja demo nadaje role z góry.
- Panel nie ma logowania — podział na porty rozdziela użytkowników, ale nie jest kontrolą dostępu; firmę w Spedycji wybiera się na ekranie startowym.
- Jeden serwer sztabu, jeden region (Warszawa).

**Dalszy rozwój:**

- **Moduł w mObywatelu** — publiczna część systemu jako moduł aplikacji, którą ma już znacząca część społeczeństwa (uzasadnienie w 2.4).
- **Radia LoRa w pojazdach** — kilometry zamiast metrów na jeden przeskok.
- **Szyfrowanie zleceń dla adresatów** — telefony mieszkańców przenoszą, ale nie odczytają.
- **Jeden podpis na ciąg zdarzeń autora** — dalsza oszczędność transferu.
- Wiele regionów, wysoka dostępność serwera, integracja z systemami magazynowymi.

---

## 10. Dane i licencje

| Źródło | Użycie | Licencja |
|---|---|---|
| OpenStreetMap | graf drogowy `data/graph/warszawa.szg` i podkład mapy | ODbL 1.0 |
| Protomaps (z OSM i Natural Earth) | kafle `data/tiles/*.pmtiles` | ODbL / domena publiczna |
| Noto Sans | czcionki map offline | SIL OFL 1.1 |
| tangrams/icons | ikony map | MIT |
| Inter | czcionka interfejsu | SIL OFL 1.1 |

Budowanie danych map: `docker compose --profile tools run --rm data` (szczegóły w [docs/dane.md](docs/dane.md)).

Szczegółowa specyfikacja (format zdarzeń, protokół, API, planista, trasy): [docs/spec/03-model-danych-i-protokol.md](docs/spec/03-model-danych-i-protokol.md), [docs/spec/04-planista.md](docs/spec/04-planista.md), [docs/spec/05-serwer-api.md](docs/spec/05-serwer-api.md), [docs/spec/06-trasy-i-mapy.md](docs/spec/06-trasy-i-mapy.md).

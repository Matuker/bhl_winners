# 01 — Decyzje, zakres, ryzyka

Kryteria oceny w skrócie: **I** innowacyjność 30%, **O** odporność 20%, **P** praktyczność 20%, **D** design 20%, **K** kompletność 10%.

## 1. Decyzje architektoniczne

| Obszar | Decyzja | Uzasadnienie | Kryterium |
|---|---|---|---|
| Język backendu | **Rust** (axum + tokio) | Jeden plik wykonywalny bez zależności, działa na laptopie i Raspberry Pi. Kompilator wyłapuje błędy integracji między modułami pisanymi równolegle przez agentów. Planista deterministyczny i szybki. | O, K |
| Baza serwera | **SQLite w trybie WAL** (rusqlite, wersja wbudowana) | Jedna tabela dziennika zdarzeń. Stan odtwarzany z dziennika po restarcie. Zero usług zewnętrznych. | O, K |
| Stan serwera | Projekcja w pamięci (`World`) składana ze zdarzeń | Restart = ponowne odtworzenie. Brak migracji i rozjazdu między tabelami. | K |
| Format wiadomości | **Protocol Buffers (proto3)**, podpis nad surowymi bajtami `EventBody` | Zgłoszenie potrzeby ok. 105 B zamiast ok. 400 B w JSON. Podpisujemy bajty, więc nie potrzebujemy kanonicznej serializacji. | O |
| Podpisy | **Ed25519**; `ed25519-dalek` (Rust), `cryptography` (Dart) | Podpis 64 B, weryfikacja offline, klucz publiczny sztabu wgrany w aplikację. | O, I |
| Aplikacja mobilna | **Flutter (Android)**, jedna aplikacja z wyborem roli | Wspólny rdzeń (dziennik, synchronizacja, mesh) dla trzech ról. Buduje się też na Windows, więc agenci mogą ją uruchamiać bez telefonu. | P, D |
| Baza na telefonie | pakiet `sqlite3` + `sqlite3_flutter_libs` | Ta sama tabela co na serwerze, bez generatorów kodu. Działa na Androidzie i Windows. | O |
| Mesh | **Nearby Connections** (strategia P2P_CLUSTER) + **transport LAN** (UDP + TCP) za wspólnym interfejsem | Protokół synchronizacji nie zależy od transportu. LAN jest planem B i jedynym transportem, który agenci przetestują bez telefonów. | O, K |
| Trasy | **Graf drogowy z OpenStreetMap na urządzeniu** (ok. 1 MB), A* w Dart i Dijkstra w Rust | Objazd liczony offline na telefonie. Trasy nie są przesyłane w ogóle. Fallback tras pobranych z góry odrzucony: nie reaguje na nowe blokady. | I, O |
| Mapy | Wektorowy **PMTiles** dla Warszawy; plan B: mapa schematyczna rysowana z grafu | Jeden plik, zero serwera kafli. Plan B kosztuje 0 dodatkowych bajtów. | O, D |
| Panel web | **React + TypeScript + Vite**, Tailwind v4, MapLibre GL JS | Cienki klient: pełny stan przez WebSocket. Serwer podaje zbudowany panel z tego samego pliku wykonywalnego. | D, K |
| Uruchomienie | **`docker compose up`** (podstawowe); natywnie `cargo run -p sz-server` | Jedna komenda; serwer sam ładuje scenariusz i podaje panel. `docker compose --profile demo up` dodaje symulowane telefony, więc juror widzi całą ścieżkę bez sprzętu. | K, P |
| Konteneryzacja | Wszystko, co się uruchamia, testuje na bramkach i buduje odtwarzalnie, ma usługę w `docker-compose.yml`; pętla pracy implementatorów zostaje natywna (rozdz. 12) | Odtwarzalność dla jury i zgodność z docelowym Linuksem; maszyna wirtualna Dockera ma ok. 8 GB RAM, więc 12 równoległych kompilacji w kontenerach się nie zmieści | K, O |

### Rust a alternatywy

| Opcja | Za | Przeciw | Werdykt |
|---|---|---|---|
| **Rust** | Zainstalowany na maszynie; jeden plik binarny; silny system typów chroni kontrakty między agentami; szybki ALNS | Dłuższa kompilacja; ostrzejsza krzywa przy współbieżności | **Wybrany** |
| Go | Prostszy, szybka kompilacja | Brak na maszynie; słabsze typy sum dla zdarzeń; mniejszy argument „ambitnego backendu” | Odrzucony |
| Elixir/OTP | Drzewa nadzoru jako argument niezawodności | Brak na maszynie; słaby do obliczeń ALNS; trudniejszy „jeden plik” | Odrzucony |

Ocena ryzyka: kod piszą agenci, nie ludzie uczący się języka, więc znajomość Rusta w zespole nie jest wąskim gardłem. Ryzyko ograniczamy prostą współbieżnością: jeden wątek-właściciel stanu, komunikacja kanałami, planista w `spawn_blocking`.

## 2. Zakres MoSCoW

### Musi być (bez tego nie ma demo)

- Podpisany dziennik zdarzeń, weryfikacja, odrzucanie fałszywek, idempotentne przyjmowanie.
- Synchronizacja przez skrót stanu: telefon ↔ serwer (HTTP) i telefon ↔ telefon (co najmniej jeden transport bezpośredni).
- Pełna ścieżka: zgłoszenie potrzeby → podpowiedź planu z wyjaśnieniem → zatwierdzenie → oferta → odmowa → przeliczenie przyrostowe → potwierdzenie kierowcy → odbiór → dostawa → potwierdzenie placówki → zamknięcie.
- Pilność wyliczana z „na ile wystarczy”, lista potrzeb sortowana automatycznie.
- Rezerwacje magazynowe i prognoza wyczerpania (placówki i magazyny).
- Zgłoszenie utrudnienia jednym dotknięciem, wiarygodność z niezależnych potwierdzeń, propozycja objazdu liczona na telefonie.
- Publiczna mapa pomocy z wiekiem i źródłem każdej informacji.
- Widok topologii z licznikiem bajtów.
- Odtworzenie stanu serwera po restarcie.
- Symulator urządzeń (test E2E i zapasowe demo).
- Ciemny interfejs o wysokim kontraście, główna akcja w 1–2 dotknięciach.
- README z diagramem, uruchomieniem i opisem technologii.
- Kontenery: serwer z panelem, symulator, testy Rust i web, scenariusz E2E, generowanie kodu z proto, budowanie danych map (rozdz. 12).

### Powinno być

- Nearby Connections na prawdziwych telefonach (cel demo; LAN jest gwarancją).
- Zdublowanie pilnego zlecenia u innego kierowcy przy braku kontaktu.
- Unieważnianie kluczy.
- Kafle PMTiles w aplikacji mobilnej (schemat z grafu jest w „musi”).
- Ręczne tworzenie zlecenia i zmiana statusu punktu bez konta przez sztab.
- Okna synchronizacji i tryb niskiej baterii.
- Komunikaty sztabu.
- Kontenery dla testów Flutter i budowania APK.

### Mogłoby być

- Czat, rejestracja klucza kodem QR, przekazanie danych kodem QR, szyfrowanie dla adresatów, zamiana kierowcy przez spedytora.

### Tylko na slajdzie

- SMS, LoRa, moduł mObywatela, wysoka dostępność serwera, wiele regionów, nawigacja zakręt po zakręcie.

## 3. Odpowiedzi na otwarte pytania (decyzje dla MVP)

| # | Pytanie | Decyzja |
|---|---|---|
| 1 | Sztab przydziela kierowcę czy spedytor? | **Planista wskazuje konkretny pojazd**, bo potrzebuje pozycji i pojemności. Oferta idzie do spedytora tej firmy, który akceptuje albo odrzuca jednym kliknięciem. Zamiana kierowcy w obrębie floty: „mogłoby być”. |
| 2 | Czy kierowca może odrzucić zadanie? | Tak. Odmowa wyklucza ten pojazd dla tego zlecenia i uruchamia przeliczenie przyrostowe. Kolejka kierowcy się nie zmienia. |
| 3 | Kiedy można zdublować zlecenie? | Brak odpowiedzi kierowcy: krytyczne po 10 min (demo: 60 s), pozostałe po 30 min (demo: 3 min). Pierwszy kierowca dostaje propozycję anulowania przy najbliższym kontakcie. Brak odpowiedzi spedytora na ofertę: 5/10/20/30 min zależnie od pilności (demo: 45/60/90/120 s), potem oferta idzie automatycznie do kolejnego przewoźnika. |
| 4 | Jak placówki i spedytorzy dostają klucze? | Sztab wystawia podpisane nadanie klucza (`KeyGrant`): klucz publiczny, rola, podmiot. Urządzenie generuje parę kluczy lokalnie. W demo klucze są wyprowadzane deterministycznie z frazy scenariusza, a tożsamość wybiera się z listy. Rejestracja kodem QR: „mogłoby być”. |
| 5 | Jaki obszar map pobiera kierowca? | Całe miasto demo: graf ok. 1 MB i kafle ok. 15–25 MB wbudowane w aplikację. Korytarze tras nie są potrzebne, bo trasę liczy telefon. |
| 6 | Kto aktualizuje punkty bez konta? | Sztab, w ich imieniu, z panelu. Wpis jest podpisany kluczem sztabu i ma to źródło widoczne w aplikacji. |
| 7 | Obciążenie baterii przez mesh? | Synchronizacja w oknach: 15 s co 60 s, w trybie niskiej baterii 10 s co 5 min. Mieszkaniec widzi ekran „Twój telefon pomaga” z liczbą przekazanych komunikatów. Realny pomiar zużycia: po hackathonie. |
| 8 | Nazwa | Zostaje **SZTAFETA**: dobrze opisuje zasadę „przechowaj, przewieź, przekaż”. |

## 4. Ryzyka i plany B

| Ryzyko | Prawdop. | Plan B | Kiedy decyzja |
|---|---|---|---|
| Nearby Connections nie działa stabilnie (uprawnienia, producenci telefonów) | wysokie | Transport LAN na hotspocie bez internetu; przełącznik „odetnij serwer” na urządzeniu pokazuje przejście na mesh | T+2:30 budowy; ostatecznie przed nagraniem demo |
| Uprawnienia Androida (Bluetooth, lokalizacja, urządzenia w pobliżu) | średnie | Ekran uprawnień z jednym przyciskiem i czytelnym opisem braków; test na docelowych telefonach przy pierwszym APK | T+1:30 |
| Kafle PMTiles w Flutterze nie działają w limicie 30 min | średnie | Mapa schematyczna z grafu (gotowa wcześniej jako warstwa bazowa) | w paczce M6 |
| Rozjazd implementacji Rust i Dart | średnie | Wektory zgodności generowane przez Rust i sprawdzane w testach Dart; test Dart ↔ prawdziwy serwer | bramka G2 |
| ALNS wolny albo niestabilny | niskie | Skala demo to 6 pojazdów i do 30 zleceń. Limit czasu 1,5 s; przy przekroczeniu zwracamy rozwiązanie zachłanne | — |
| Integracja trzech komponentów | wysokie | Kontrakty zamrożone w fali 0; panel i ekrany budowane na danych wzorcowych; symulator zamiast telefonów; scalanie paczek dopiero po recenzji i testach | bramki G1–G3 |
| Kolizje agentów w repozytorium | średnie | Rozłączna własność ścieżek, osobne drzewo robocze na paczkę, kontrakty zmienia tylko orkiestrator | cały czas |
| Kontener serwera niewidoczny dla telefonów albo niestabilny Docker Desktop | niskie | Natywny `sz-server` z tym samym plikiem danych; oba warianty sprawdzone przed demo | po bramce G2 |
| Różnice Windows ↔ Linux (końce linii, ścieżki) wychodzą dopiero w kontenerze | średnie | `.gitattributes` z `eol=lf` od fali 0; każda bramka przechodzi w kontenerach | bramki G0–G2 |
| Awaria na scenie | średnie | Nagranie całego demo; symulator odtwarza scenariusz bez telefonów | przed 11:00 |
| Pobranie danych OSM i kafli wymaga internetu | niskie | Robimy to w fali 0 i commitujemy pliki | T+0:45 |

## 5. Czego nie zdążymy i mówimy to wprost

- Szyfrowanie zleceń dla adresatów: nie w 4 h. Slajd z projektem (zapieczętowana koperta X25519).
- Prawdziwe kanały SMS i LoRa: atrapa w interfejsie („kanał niedostępny w demo”) i slajd.
- Pomiar zużycia baterii: deklarujemy mechanizmy, nie liczby.
- Panel web w pełni offline z kolejką poleceń: nie. Panel pokazuje wiek danych i przechodzi w tryb tylko do odczytu, gdy traci serwer.

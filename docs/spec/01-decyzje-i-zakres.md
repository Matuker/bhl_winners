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
| Aplikacja mobilna | **Flutter (Android)**, jedna aplikacja; widok zależy od roli nadanej przez sztab | Wspólny rdzeń (dziennik, synchronizacja, mesh) dla trzech ról. Buduje się też na Windows, więc agenci mogą ją uruchamiać bez telefonu. | P, D |
| Baza na telefonie | pakiet `sqlite3` + `sqlite3_flutter_libs` | Ta sama tabela co na serwerze, bez generatorów kodu. Działa na Androidzie i Windows. | O |
| Mesh | **Nearby Connections po Bluetooth** (strategia P2P_CLUSTER) jako transport pokazu, w trybie samolotowym; **transport LAN** (UDP + TCP) za tym samym interfejsem | Tryb samolotowy jest obowiązkowym elementem pokazu, więc Nearby jest w zakresie „musi być”. Protokół synchronizacji nie zależy od transportu. LAN pozwala agentom testować bez telefonów; w pokazie zastępuje Nearby tylko po decyzji człowieka. | O, K |
| Oszczędzanie transferu | Skrót stanu 8 B przy kontakcie bez zmian; kompresja paczek DEFLATE ze wspólnym słownikiem; wyjaśnienia jako kody; trzy liczniki na żywo (rozdz. 03, sekcja 9) | Bluetooth przenosi mało, a po przerwie w łączności do nadrobienia jest dużo. Podpisu (64 B) nie da się skompresować, więc oszczędzamy wszędzie indziej i pokazujemy pomiar, nie deklarację. | O |
| Role | Rola wyłącznie z nadania sztabu (`KeyGrant`); bez przełącznika ról w aplikacji; w demo telefony aktywowane wcześniej (rozdz. 05, sekcja 9) | Nikt nie może sam ogłosić się kierowcą ani placówką. Jeden klucz to jedna rola. | P, O |
| Ewidencja magazynów | Stany wpisuje magazynier (osobna rola); serwer jest systemem, który je zna: gdzie jest towar, ile wolne, na ile wystarczy; z niej powstają zlecenia przewozu dla firm (rozdz. 05, sekcja 8) | Bez wiedzy o towarze nie da się zlecić przewozu. Stany idą tylko z telefonu magazyniera na serwer i nigdzie dalej. | P, I |
| Wygląd | Minimalistyczny, profesjonalny interfejs operacyjny z kilkoma zaplanowanymi efektownymi momentami (rozdz. 07, sekcja 5) | Ma przyciągać wzrok precyzją i ruchem, który coś znaczy; bez gradientów, szkła, emoji i ozdobników. | D |
| Trasy | **Graf drogowy z OpenStreetMap na urządzeniu** (ok. 1 MB), A* w Dart i Dijkstra w Rust | Objazd liczony offline na telefonie. Trasy nie są przesyłane w ogóle. Fallback tras pobranych z góry odrzucony: nie reaguje na nowe blokady. | I, O |
| Mapy | Wektorowy **PMTiles** dla Warszawy; w aplikacji dodatkowo mapa schematyczna rysowana z grafu (tryb oszczędny) | Jeden plik, zero serwera kafli. Mapa schematyczna kosztuje 0 dodatkowych bajtów; o podkładzie domyślnym w pokazie decyduje człowiek. | O, D |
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
- Synchronizacja przez skrót stanu: telefon ↔ serwer (HTTP) i telefon ↔ telefon.
- **Nearby Connections po Bluetooth na prawdziwych telefonach w trybie samolotowym** (obowiązkowy element pokazu).
- Oszczędzanie transferu: skrót 8 B przy kontakcie bez zmian, kompresja paczek ze słownikiem, liczniki na łączu / przed kompresją / jako JSON.
- Rola wyłącznie z nadania sztabu; aktywacja demo do przygotowania telefonów.
- Rola magazyniera: własny klucz, ekran stanu magazynu w aplikacji, stany wysyłane tylko bezpośrednio na serwer.
- Pełna ścieżka: zgłoszenie potrzeby → podpowiedź planu z wyjaśnieniem → zatwierdzenie → oferta → odmowa → przeliczenie przyrostowe → potwierdzenie kierowcy → odbiór → dostawa → potwierdzenie placówki → zamknięcie.
- Pilność wyliczana z „na ile wystarczy”, lista potrzeb sortowana automatycznie.
- Ewidencja magazynów: gdzie jest towar (stan, rezerwacje, dostępne, wiek), wybór magazynu, „Zleć przewóz” do firm, prognoza wyczerpania (placówki i magazyny).
- Zgłoszenie utrudnienia jednym dotknięciem, wiarygodność z niezależnych potwierdzeń, propozycja objazdu liczona na telefonie.
- Publiczna mapa pomocy z wiekiem i źródłem każdej informacji.
- Widok topologii z licznikiem bajtów.
- Odtworzenie stanu serwera po restarcie.
- Symulator urządzeń (test E2E, pokaz bez sprzętu dla jury).
- Minimalistyczny, profesjonalny interfejs: ciemny, wysoki kontrast, główna akcja w 1–2 dotknięciach, zaplanowane efektowne momenty.
- README z diagramem, uruchomieniem i opisem technologii.
- Kontenery: serwer z panelem, symulator, testy Rust i web, scenariusz E2E, generowanie kodu z proto, budowanie danych map (rozdz. 12).

### Powinno być

- Zdublowanie pilnego zlecenia u innego kierowcy przy braku kontaktu.
- Unieważnianie kluczy.
- Kafle PMTiles w aplikacji mobilnej (schemat z grafu jest w „musi”).
- Rejestracja urządzeń: prośba o rolę z telefonu i nadanie w panelu sztabu.
- Przesunięcia między magazynami z alertu prognozy.
- Zmiana statusu punktu bez konta przez sztab.
- Okna synchronizacji i tryb niskiej baterii.
- Komunikaty sztabu.
- Kontenery dla testów Flutter i budowania APK.

### Mogłoby być

- Czat, przekazanie danych kodem QR, szyfrowanie dla adresatów, zamiana kierowcy przez spedytora, dwie dystrybucje aplikacji (publiczna i floty), podpis głowy łańcucha (jeden podpis na ciąg zdarzeń autora).

### Tylko na slajdzie

- SMS, LoRa, moduł mObywatela, wysoka dostępność serwera, wiele regionów, nawigacja zakręt po zakręcie.

## 3. Odpowiedzi na otwarte pytania (decyzje dla MVP)

| # | Pytanie | Decyzja |
|---|---|---|
| 1 | Sztab przydziela kierowcę czy spedytor? | **Planista wskazuje konkretny pojazd**, bo potrzebuje pozycji i pojemności. Oferta idzie do spedytora tej firmy, który akceptuje albo odrzuca jednym kliknięciem. Zamiana kierowcy w obrębie floty: „mogłoby być”. |
| 2 | Czy kierowca może odrzucić zadanie? | Tak. Odmowa wyklucza ten pojazd dla tego zlecenia i uruchamia przeliczenie przyrostowe. Kolejka kierowcy się nie zmienia. |
| 3 | Kiedy można zdublować zlecenie? | Brak odpowiedzi kierowcy: krytyczne po 10 min (demo: 60 s), pozostałe po 30 min (demo: 3 min). Pierwszy kierowca dostaje propozycję anulowania przy najbliższym kontakcie. Brak odpowiedzi spedytora na ofertę: 5/10/20/30 min zależnie od pilności (demo: 45/60/90/120 s), potem oferta idzie automatycznie do kolejnego przewoźnika. |
| 4 | Jak placówki i spedytorzy dostają klucze i role? | Roli się nie wybiera. Urządzenie generuje parę kluczy i prosi o rolę; sztab po sprawdzeniu kodu urządzenia wystawia podpisane nadanie (`KeyGrant`: klucz publiczny, rola, podmiot). Bez nadania urządzenie jest mieszkańcem. W demo telefony są aktywowane wcześniej kluczami wyprowadzonymi z frazy scenariusza. Docelowo role są też rozdzielone na dwie dystrybucje aplikacji: publiczną i floty. |
| 5 | Jaki obszar map pobiera kierowca? | Całe miasto demo: graf ok. 1 MB i kafle ok. 15–25 MB wbudowane w aplikację. Korytarze tras nie są potrzebne, bo trasę liczy telefon. |
| 6 | Kto aktualizuje punkty bez konta? | Sztab, w ich imieniu, z panelu. Wpis jest podpisany kluczem sztabu i ma to źródło widoczne w aplikacji. |
| 7 | Obciążenie baterii przez mesh? | Synchronizacja w oknach: 15 s co 60 s, w trybie niskiej baterii 10 s co 5 min. Mieszkaniec widzi ekran „Twój telefon pomaga” z liczbą przekazanych komunikatów. Realny pomiar zużycia: po hackathonie. |
| 8 | Nazwa | **ARKA** (decyzja właściciela z 6.12.2026; wcześniej SZTAFETA). Identyfikatory techniczne zostają przy starej nazwie: pakiet aplikacji `pl.sztafeta.sztafeta`, pakiet Dart `sztafeta`, obrazy i wolumeny Dockera, format migawki, kanały i klucze ustawień. Zmiana pakietu aplikacji zrobiłaby z niej na telefonach nową aplikację bez nadanych ról. |

## 4. Ryzyka i punkty decyzyjne

**Zasada: żadne przejście na wariant zapasowy nie dzieje się automatycznie.** Gdy plan A nie działa, orkiestrator wstrzymuje tę jedną ścieżkę, przedstawia stan i warianty z kosztem każdego, a wybiera człowiek (rozdz. 09, sekcja 9). Kolumna „Co robimy z góry” to działania, które nie zmieniają planu.

| Ryzyko | Prawdop. | Co robimy z góry | Warianty, o które zapytam | Kiedy pytam |
|---|---|---|---|---|
| Nearby po Bluetooth w trybie samolotowym nie działa stabilnie na telefonach demo | wysokie | Próbny APK na Twoich telefonach już w T+0:50; ekran stanu radia i uprawnień | więcej czasu na Nearby / inna konfiguracja radia / LAN na sieci bez internetu (telefony nadal w trybie samolotowym, z Wi-Fi) | T+0:50, ponownie T+2:30 |
| Uprawnienia Androida (Bluetooth, lokalizacja, urządzenia w pobliżu) | średnie | Jeden ekran z jednym przyciskiem i listą braków; test na docelowych telefonach przy pierwszym APK | — (naprawiamy) | T+0:50 |
| Kompresja ze słownikiem niezgodna między Rust i Dart | średnie | Wektor zgodności w pierwszych 15 min paczek R2 i M2 | naprawa zaplecza zlib / kompresja bez słownika | ok. T+1:00 |
| Kafle PMTiles w Flutterze nie działają w limicie 30 min | średnie | Mapa schematyczna z grafu powstaje jako pierwsza (jest też trybem oszczędnym) | który podkład jest domyślny w pokazie | po obejrzeniu obu |
| Rozjazd implementacji Rust i Dart | średnie | Wektory zgodności; test Dart ↔ prawdziwy serwer | — (naprawiamy) | bramka G2 |
| ALNS wolny albo niestabilny | niskie | Skala demo to 6 pojazdów i do 30 zleceń; planista z założenia zwraca najlepsze rozwiązanie znalezione w 1,5 s | — | — |
| Integracja trzech komponentów | wysokie | Kontrakty zamrożone w fali 0; ekrany na danych wzorcowych; symulator; scalanie po recenzji i testach | co wypada z zakresu, gdy brakuje czasu | bramki G1–G3 |
| Kolizje agentów w repozytorium | średnie | Rozłączna własność ścieżek, osobne drzewo robocze na paczkę, kontrakty zmienia tylko orkiestrator | — | — |
| Kontener serwera niewidoczny dla telefonów albo niestabilny Docker Desktop | niskie | Oba sposoby uruchomienia sprawdzone przed pokazem | kontener / natywny plik na scenie | po bramce G2 |
| Różnice Windows ↔ Linux wychodzą dopiero w kontenerze | średnie | `.gitattributes` z `eol=lf` od fali 0; każda bramka przechodzi w kontenerach | — (naprawiamy) | bramki G0–G2 |
| Interfejs wychodzi „generyczny” | średnie | Kierunek wizualny i lista zakazów w specyfikacji; wzornik komponentów do Twojej akceptacji przed ekranami; recenzja wizualna każdej paczki interfejsu | poprawki wzornika | bramka G0 |
| Awaria na scenie | średnie | Nagranie całego pokazu; symulator w kontenerze | co pokazujemy na żywo, a co z nagrania | po próbach, przed 11:00 |
| Pobranie danych OSM i kafli wymaga internetu | niskie | Fala 0, pliki w repozytorium | — | — |

## 5. Czego nie zdążymy i mówimy to wprost

- Szyfrowanie zleceń dla adresatów: nie w 4 h. Slajd z projektem (zapieczętowana koperta X25519).
- Prawdziwe kanały SMS i LoRa: atrapa w interfejsie („kanał niedostępny w demo”) i slajd.
- Pomiar zużycia baterii: deklarujemy mechanizmy, nie liczby.
- Panel web w pełni offline z kolejką poleceń: nie. Panel pokazuje wiek danych i przechodzi w tryb tylko do odczytu, gdy traci serwer.

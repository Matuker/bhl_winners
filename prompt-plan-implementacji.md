# Prompt: specyfikacja i plan implementacji systemu SZTAFETA

Jesteś doświadczonym architektem systemów rozproszonych i liderem technicznym zespołu hackathonowego. Przygotuj **specyfikację systemu i plan implementacji** projektu SZTAFETA, który budujemy na hackathonie BEST Hacking League (kategoria Software). Plan ma być na tyle konkretny, żeby zespół mógł od razu dzielić zadania i zacząć kodować.

## 1. Kontekst i ograniczenia hackathonu

- Temat: „Cyfrowa Tarcza: Systemy Odporne na Kryzys”. Działający prototyp systemu zapewniającego ciągłość działania i koordynację zasobów w kryzysie (blackout, powódź, awaria infrastruktury), z uwzględnieniem: offline-first, synchronizacji po odzyskaniu łącza, minimalizacji transferu i priorytetyzacji.
- Nasz wybór: połączenie wyzwania „Dyspozytornia floty awaryjnej i mikro-logistyka kryzysowa” z koordynacją zasobów i publiczną mapą pomocy.
- **Czas:** praca do 12:00 w niedzielę 6.12.2026; prezentację wysyłamy do 11:45. Teraz jest ok. 16:00 w sobotę 5.12, czyli zostało ok. 19 godzin, łącznie z nocą.
- **Cały kod musi powstać w czasie hackathonu.** Materiały ze starego projektu (sekcja 4) służą wyłącznie jako wiedza i inspiracja. Nie kopiujemy z nich kodu, plików ani struktury repozytorium. Jury ocenia kod i historię commitów.
- Preeliminacje: jury przegląda kod i prezentację bez nas. Finał: 5 minut prezentacji z demo na żywo i 3 minuty pytań.
- Zespół: [UZUPEŁNIJ: liczba osób i kto zna co: Flutter, React/TS, Rust/Go, algorytmy]. Sprzęt do demo: [UZUPEŁNIJ: liczba telefonów z Androidem, laptopy].

### Kryteria oceny (wagi): każda decyzja ma któreś z nich wzmacniać

| Kryterium | Waga | Co konkretnie jury chce zobaczyć |
|---|---|---|
| Pomysłowość i innowacyjność | 30% | np. odsiewanie fałszywych alarmów, dynamiczne ustalanie ścieżek przy awariach, symulacja czasu przetrwania zasobów |
| Związek z inżynierią odpornościową | 20% | działanie offline, brak chmury, niestabilne łącze, minimalizacja transferu, oszczędzanie energii |
| Praktyczne zastosowanie | 20% | realna użyteczność, kompletny proces od zgłoszenia do reakcji |
| Design i łatwość interakcji | 20% | wysoki kontrast, jasna hierarchia, obsługa bez instrukcji, minimum kliknięć w stresie |
| Kompletność i wartość wdrożeniowa | 10% | stabilność, poprawna synchronizacja i obsługa konfliktów po odzyskaniu sieci, potencjał wdrożenia |

## 2. Dokument bazowy

Podstawą jest opis systemu w pliku `SZTAFETA — opis systemu.md` (w repo `bhl_winners`). **Przeczytaj go w całości.** Zawiera wizję, siedem zasad projektowych, pięć ról, komponenty, siedmiokrokowy przepływ od zgłoszenia do dostawy, kanały łączności, priorytety transmisji, reguły konfliktów dla każdego typu danych, bezpieczeństwo (podpisy, szyfrowanie, unieważnianie kluczy), integrację z mObywatelem, zakres MVP, scenariusz demo i otwarte pytania. Zasady projektowe z tego dokumentu są wiążące, w szczególności: **kolejka kierowcy zmienia się tylko po jego potwierdzeniu**, **każda informacja pokazuje swój wiek i źródło**, **każdy komunikat jest podpisany**, **mieszkaniec tylko czyta**.

## 3. Decyzje podjęte po dyskusji (uzupełniają dokument bazowy)

### 3.1 Zakres i podział aplikacji
- **Jedna aplikacja mobilna Flutter (Android) z wyborem roli**: kierowca / placówka / mieszkaniec. Wspólna warstwa: lokalna baza, synchronizacja, mesh, podpisy, mapy offline.
- **Jeden panel webowy** (React + TypeScript) z dwiema rolami: sztab i spedytor.
- **Serwer centralny.** To nie chmura, tylko laptop w sztabie albo Raspberry Pi. Musi działać bez internetu w sieci lokalnej. Każde urządzenie z internetem jest bramą.
- SMS i LoRa: w MVP atrapa i wizja na slajdzie. Szyfrowanie dla adresatów: opcjonalne, jeśli zostanie czas. **Podpisy są obowiązkowe.**

### 3.2 Część inteligentna: planowanie zleceń (główny element innowacyjności)
- **Pilność wyliczana z zapasów:** placówka w zgłoszeniu podaje, na ile wystarczy jej zapas („woda na 6 h”). Wynika z tego termin i priorytet, który rośnie z upływem czasu. Sztab widzi automatycznie posortowaną listę potrzeb.
- **Planista ALNS napisany od nowa** (Adaptive Large Neighborhood Search). Operatory usuwania: losowy i „najgorszy”. Operatory wstawiania: zachłanny i regret-2. Mały model: pojemność pojazdu, priorytet, termin z „na ile wystarczy”, odległość lub czas przejazdu, dostępność towaru w magazynie. Bez budżetów, ADR i chłodni. Limit czasu przeliczenia ok. 1–2 s.
- **Cykl ofert do firm (spedytorów):** plan zamienia się w oferty. Każda oferta ma trzy stany: **zaakceptowana / odrzucona / brak odpowiedzi**. Brak odpowiedzi po czasie zależnym od pilności (w demo ok. 1 min) traktujemy jak odmowę, a pilne zlecenie można zdublować.
- **Przeliczanie po odmowie jest przyrostowe:** zaakceptowane przydziały są **zamrożone**. ALNS wstawia tylko zlecenia odrzucone lub bez odpowiedzi. Funkcja celu zawiera **karę za każdą zmianę istniejącego planu**, bo plan ma być stabilny.
- **Wyjaśnienie decyzji:** przy każdym przydziale jedno zdanie, dlaczego właśnie ten kierowca (np. „K3: 12 min bliżej, wolna pojemność, zlecenie krytyczne”). Sztab zatwierdza podpowiedź jednym kliknięciem.
- **Magazyny:** utworzenie zlecenia **rezerwuje** towar, a stan spada dopiero przy odbiorze. Odrzucenie lub anulowanie zwalnia rezerwację. Stany mają wiek informacji.
- **Prognoza wyczerpania:** „W2 przy obecnym tempie skończy się woda za 9 h; najbliższy zapas: W5”. Dotyczy magazynów i placówek, a alert pojawia się z wyprzedzeniem. To jest „symulacja czasu przetrwania” z kryteriów.

### 3.3 Trasy i utrudnienia
- Kierowca zgłasza utrudnienie jednym dotknięciem (zalana ulica, nieprzejezdny most). **Wiarygodność rośnie z kolejnymi niezależnymi potwierdzeniami**, a wpis wygasa po czasie. W interfejsie pokazujemy wiarygodność.
- **Dynamiczne przeliczanie tras:** zablokowane odcinki są usuwane z grafu drogowego, a trasy, które przez nie przechodzą, są przeliczane i **proponowane** kierowcom do potwierdzenia. Preferowane: lekki graf drogowy miasta demo (z OpenStreetMap) zapisany na urządzeniu, żeby przeliczać także offline. Fallback: trasy alternatywne pobrane z góry. Wybierz i uzasadnij.
- Mapy offline: jeden plik (np. PMTiles albo MBTiles) dla miasta demo, wbudowany w aplikację albo pobierany przy synchronizacji.

### 3.4 Łączność, transfer i energia
- **Mesh:** Google Nearby Connections (Android–Android) przez Flutter. Wymiana typu „przechowaj, przewieź, przekaż”, a pojazdy floty fizycznie przewożą dane. **Plan B ustalony z góry:** przekazanie przez kod QR (animowany lub wielokrotny) albo lokalny hotspot Wi-Fi z serwerem, gdyby mesh nie działał do ustalonej godziny.
- **Minimalizacja transferu:** binarny format wiadomości (np. Protocol Buffers ze wspólnym schematem dla Rust, Dart i TypeScript), wymiana tylko brakujących zmian, kompresja paczek. Uzgodnienie stanu przez **skrót stanu** (np. wektor wersji „autor → najwyższy numer sekwencyjny”, kilkaset bajtów), potem przesyłanie wyłącznie brakujących zdarzeń.
- **Priorytety transmisji** (z dokumentu bazowego): 1) potrzeby medyczne i zagrożenie życia, unieważnione klucze; 2) zmiany zleceń i potwierdzenia; 3) utrudnienia; 4) dostępność punktów; 5) czat; 6) mapy. Przy krótkim kontakcie idą tylko najważniejsze.
- **Model danych:** podpisany (Ed25519), dopisywany dziennik zdarzeń dla każdego autora. Znaczniki czasu odporne na rozjechane zegary (np. hybrydowy zegar logiczny), identyfikatory, priorytet, czas ważności. Reguły łączenia dla każdego typu danych jak w tabeli w dokumencie bazowym. Komunikaty z nieważnym podpisem są odrzucane i nie są przekazywane dalej.
- **Energia:** synchronizacja w krótkich oknach zamiast ciągłego skanowania, adaptacyjna częstotliwość GPS, ciemny motyw o wysokim kontraście (oszczędny na OLED), tryb niskiej baterii.

### 3.5 Backend: technologia
- **Nie Python.** Backend ma być ambitny i niezawodny, bo sama technologia jest argumentem za odpornością. Moja propozycja do oceny: **Rust** (np. axum + tokio, SQLite w trybie WAL), czyli **jeden statyczny plik wykonywalny**, który uruchamia się na laptopie albo Raspberry Pi bez dodatkowych zależności. Planista ALNS jako osobny moduł w Rust, bo jest wydajny i deterministycznie testowalny.
- Oceń alternatywy (Go; Elixir/OTP, który wnosi drzewa nadzoru jako argument niezawodności) pod kątem ryzyka w 19 godzin przy umiejętnościach zespołu i **podejmij decyzję z uzasadnieniem**. Jeśli zespół nie zna wybranego języka, oceń realnie, czy to nie zagraża ukończeniu projektu.
- Wymagania niezależnie od języka: działanie bez internetu, odporność na restart (stan na dysku, odtwarzanie z dziennika zdarzeń), idempotentne przyjmowanie zdarzeń (duplikaty przychodzące różnymi drogami w meshu), uruchomienie jedną komendą (`docker compose up` albo jeden plik binarny).

### 3.6 Demo (5 minut) i to, co musi być widoczne
- Rozszerzony scenariusz z dokumentu bazowego oraz:
  - **widok topologii na projektorze:** telefony jako węzły, komunikaty przeskakujące „placówka → mieszkaniec → brama → serwer”, licznik bajtów przy każdej wiadomości;
  - **firma odrzuca zlecenie,** po kilku sekundach jest nowy przydział z wyjaśnieniem, a zaakceptowane trasy pozostają bez zmian;
  - **zgłoszenie blokady drogi** powoduje przeliczenie trasy i propozycję dla kierowcy;
  - **wstrzyknięta fałszywka** (niepodpisane „zamknięcie drogi”) zostaje odrzucona przez telefony.
- Nagranie całego demo jako zapas na wypadek awarii na scenie.

## 4. Materiały ze starego projektu (tylko jako wiedza, bez kopiowania kodu)

Ścieżka: `C:\Users\mateu\Desktop\synch\konkursy\hackathon1\UkraineDayHackathon`. Jeśli masz dostęp do plików, przejrzyj: `ALNS_SCALING.md`, `API_SCHEME.md`, `backend/BACKEND.md`, `backend/app/events/` (dziennik zdarzeń i przejścia stanów misji), `engine/main.py` (silnik ALNS), `drivers_app/` (aplikacja kierowcy we Flutterze), `frontend/style_guides/`.

Podsumowanie, jeśli nie masz dostępu: był to system logistyki kryzysowej z flotą ciężarówek. Silnik ALNS przydzielał misje (skąd, dokąd, termin, waga i objętość, wymagania specjalne) pojazdom i przewoźnikom, w tym przeliczanie po awarii pojazdu. Aplikacja kierowcy we Flutterze pokazywała zadania, zgłaszanie opóźnień i zakończenie dostawy. Panel koordynatora był w React + TS, backend w FastAPI z PostGIS. Historia misji była zapisywana jako dziennik zdarzeń (NEW → ACCEPTED → IN_PROGRESS → DONE). Rekomendacje misji tworzył GPT-4o.

**Co zmieniamy względem starego projektu:** tamten system był scentralizowany i zależny od chmury. Teraz:
- aplikacje działają offline;
- dziennik zdarzeń staje się **mechanizmem synchronizacji między urządzeniami**, a nie tylko historią;
- usuwamy zależność od chmurowego LLM;
- planowanie działa lokalnie na serwerze w sztabie;
- zakres jest mniejszy: jedno miasto, kilka ekip, kilkanaście punktów.

## 5. Czego od ciebie oczekuję (struktura odpowiedzi)

1. **Decyzje architektoniczne** z krótkim uzasadnieniem i odniesieniem do kryteriów oceny: język backendu, baza danych, format wiadomości, biblioteki Flutter i React (mapy, mesh, kryptografia, lokalna baza).
2. **Architektura:** komponenty, odpowiedzialności, przepływ danych; diagram w Mermaid.
3. **Model danych i protokół:** schemat zdarzeń (pola, typy, rozmiary w bajtach), typy zdarzeń, wektor wersji i uzgadnianie stanu, kolejka priorytetowa transmisji, wygasanie wpisów, reguły konfliktów dla każdego typu danych z przykładami.
4. **Specyfikacja planisty:** model, funkcja celu (z karą za zmiany planu), operatory ALNS, zamrażanie zaakceptowanych przydziałów, cykl ofert (akceptacja / odmowa / brak odpowiedzi), rezerwacje magazynowe, prognoza wyczerpania, generowanie wyjaśnień, limity czasu.
5. **API serwera i kontrakt synchronizacji** (endpointy lub wiadomości), w tym endpoint, przez który brama wysyła zdarzenia zebrane z meshu.
6. **Ekrany dla każdej roli:** lista ekranów, kluczowe akcje z liczbą kliknięć (cel: najważniejsza akcja w 1–2 kliknięciach), zasady wizualne (kontrast, hierarchia, oznaczenia wieku informacji i wiarygodności).
7. **Plan pracy godzina po godzinie do 12:00** w podziale na osoby: punkty kontrolne (np. „do 22:00 dwa telefony wymieniają podpisane zdarzenie”), momenty integracji, godzina ostatecznej decyzji o planie B dla meshu, **zamrożenie funkcji** (np. 8:00) i czas na prezentację oraz nagranie demo.
8. **Priorytetyzacja zakresu w formie MoSCoW:** co jest niezbędne do demo, co dodatkowe, co tylko na slajdzie.
9. **Ryzyka i plany B** dla każdego ryzyka (mesh, uprawnienia Androida, mapy offline, wydajność ALNS, integracja trzech komponentów).
10. **Testy:** co testujemy automatycznie. Minimum: łączenie zdarzeń i konflikty, idempotencja, weryfikacja podpisów, przeliczanie przyrostowe ALNS z zamrożonymi przydziałami, rezerwacje.
11. **Struktura repozytorium i plan dokumentacji:** README z diagramem, uruchomieniem jedną komendą, opisem technologii (wymóg regulaminu) i sekcją „jak spełniamy kryteria”.
12. **Konspekt prezentacji na 5 minut:** scenariusz otwarcia oparty na realnym zdarzeniu (np. blackout w Hiszpanii i Portugalii 28.04.2025), demo na żywo, slajd z kryteriami.
13. **Odpowiedzi na otwarte pytania z dokumentu bazowego** jako konkretne decyzje dla MVP.

Pisz po polsku, zwięźle i konkretnie: tabele, listy, kod tylko tam, gdzie definiuje kontrakt (schematy, sygnatury). Jeśli czegoś nie da się zrobić w dostępnym czasie, powiedz to wprost i zaproponuj cięcie. Jeśli brakuje ci informacji, wypisz założenia, które przyjmujesz, zamiast pytać.

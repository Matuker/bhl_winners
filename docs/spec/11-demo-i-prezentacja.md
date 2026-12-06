# 11 — Demo, prezentacja, dokumentacja

## 1. Scenariusz danych (Warszawa)

Plik `data/scenario/warszawa.json`. Obsada wystarczająca do demo i nieprzytłaczająca na mapie.

| Typ | Liczba | Przykłady |
|---|---|---|
| Szpitale | 3 | Szpital Praski (prawy brzeg), Szpital Dzieciątka Jezus, Szpital Czerniakowski |
| Punkty pomocy | 2 | Plac Defilad, Politechnika — Gmach Główny |
| Schronienie | 1 | Torwar |
| Punkty poboru wody | 2 | Plac Wileński, Pole Mokotowskie |
| Magazyny | 3 | W1 Odolany, W2 Port Praski, W3 Siekierki — każdy z magazynierem (własny klucz) |
| Przewoźnicy | 3 | TransMaz, SpedPol, Flota Miejska |
| Pojazdy z kierowcami | 6 | K1–K6, po dwa na firmę, pojemność 6–12 j.ł. |
| Produkty | 6 | woda, żywność, leki, paliwo, koce, agregaty |

Układ jest dobrany pod blokadę mostu: szpital po prawej stronie Wisły, najlepiej zaopatrzony magazyn po lewej. Zablokowanie mostu Śląsko-Dąbrowskiego wymusza objazd innym mostem i jest widoczne na mapie z daleka. Współrzędne weryfikuje paczka S4 względem grafu.

## 2. Urządzenia w demo

| Urządzenie | Rola | Łączność |
|---|---|---|
| Laptop | serwer (kontener) + panel (trzy okna na trzech portach: Sztab centralny :8080, Spedycja :8081, Topologia :8082 na projektorze) | sieć lokalna |
| Telefon A | placówka (Szpital Praski) | **tryb samolotowy** + Bluetooth |
| Telefon B | mieszkaniec (bez nadanej roli) | **tryb samolotowy** + Bluetooth |
| Telefon C | kierowca K3, jednocześnie brama | **tryb samolotowy** + Bluetooth + Wi-Fi sieci sztabu |
| Telefon D (jeśli jest) | magazynier W2 | Wi-Fi sieci sztabu |
| Symulator | pozostali kierowcy, placówki i magazynierzy | kontener na laptopie |

**Tryb samolotowy jest obowiązkowym elementem pokazu.** Wszystkie trzy telefony mają ikonę samolotu przez cały pokaz; włączenie go na telefonach A i B odbywa się na oczach jury. Ekran jednego telefonu idzie na projektor przez USB.

**Przygotowanie przed pokazem:** telefony A i C mają role nadane wcześniej (aktywacja demo), co widać w nagłówku: „Placówka: Szpital Praski · rola nadana przez sztab”. Telefon B nie ma roli, więc jest mieszkańcem. Nikt na scenie nie wybiera roli.

## 3. Demo na żywo (ok. 3 minuty)

| # | Co robimy | Co widzi jury | Kryterium |
|---|---|---|---|
| 1 | Stan wyjściowy: wszystko online | Panel sztabu: mapa, potrzeby, flota. Na projektorze topologia. | P |
| 2 | **Tryb samolotowy** na telefonach A i B, na oczach jury; Bluetooth z powrotem włączony | Ikona samolotu. Pasek łączności: „Tryb samolotowy · Bluetooth włączony · W pobliżu: 2” | O |
| 3 | Placówka: woda, „wystarczy na 2 h”, Wyślij (3 dotknięcia) | Topologia: komunikat skacze placówka → mieszkaniec → brama → serwer, przy każdym skoku „105 B”; licznik: na łączu / przed kompresją / jako JSON. Potrzeba wskakuje na górę listy z odliczaniem. | O, D |
| 4 | Sztab: „Zatwierdź wszystkie” (1 kliknięcie) | System wie, gdzie jest towar: widok Magazyny pokazuje wodę w W2 i W1. Podpowiedź z wyjaśnieniem: „K3 (SpedPol): 12 min szybciej niż K5, zlecenie krytyczne, towar z W2”. Rezerwacja w magazynie. | I, P, D |
| 5 | Spedytor jednej firmy: „Odrzuć” | Po 2–3 s nowa oferta dla innej firmy z wyjaśnieniem; zaakceptowane trasy się nie ruszają. | I |
| 6 | Kierowca C: propozycja → „Przyjmij” | Panel: „oczekuje na potwierdzenie” zmienia się w „potwierdzone”. Wcześniej kolejka kierowcy była pusta. | P, O |
| 7 | Symulowany kierowca i sztab zgłaszają blokadę mostu | Wiarygodność rośnie 1/3 → 3/3. Telefon C: „Objazd: +6 min, omija most Śląsko-Dąbrowski” → „Jadę objazdem”. | I |
| 8 | Telefon B: „Wyślij fałszywkę” | Telefony: „Odrzucono 1 komunikat: nieważny podpis”. Topologia: czerwony komunikat odbija się. | I, O |
| 9 | Kierowca: Odebrano → Dostarczono. Placówka: „Potwierdź odbiór” | Zlecenie zamknięte; status punktu na telefonie mieszkańca zmienia się z wiekiem „przed chwilą · mesh”; prognoza magazynu: „W2: woda za ok. 9 h”. | P, K |
| 10 | (jeśli zostanie 15 s) zabicie serwera i start | Panel wraca z tym samym stanem. | K |

Przygotowane na wypadek awarii: nagranie tego przebiegu oraz `docker compose --profile demo up` odtwarzający go na symulatorze. O tym, czy i który fragment pokazujemy z nagrania albo symulatora zamiast na żywo, decydujesz Ty — orkiestrator przedstawia stan po próbach (rozdz. 09, sekcja 9).

### Stan przed testami: zapis i przywrócenie

Gdy prawdziwe telefony mają już role, a potem chcemy je testować bez psucia stanu, zapisujemy migawkę i po testach z niej wracamy:

1. Zarejestruj telefony (`POST /v1/enroll`) i nadaj im role w panelu sztabu.
2. `scripts/stan.sh zapisz` (Windows: `scripts\stan.ps1 zapisz`); plik trafia do `data/snapshots/stan-<data>.json`, skrypt drukuje podsumowanie (zdarzenia, zlecenia, otwarte potrzeby, urządzenia prawdziwe).
3. Testujemy: potrzeby, zlecenia, dostawy, utrudnienia, zmiany stanów magazynu.
4. `scripts/stan.sh przywroc <plik>` (Windows: `scripts\stan.ps1 przywroc <plik>`; `-y` / `-Yes` pomija pytanie). Serwer wraca do stanu z zapisu (`/api/state` jak w `sz-sim check-state`: bez `rev`, `now_ms`, planu, kanału, urządzeń i liczników bajtów), telefony zachowują role, numeracja zdarzeń i zleceń rośnie dalej ponad wszystko z testów.

Ograniczenie: telefony mają własne lokalne dzienniki, więc po przywróceniu telefon może nadal pokazywać pozycje z okresu testów (własne potrzeby, zlecenia, komunikaty), dopóki nie wyczyścimy danych aplikacji. Serwer takich zdarzeń nie przyjmuje ani nie rozsyła dalej. Spec: rozdz. 05, `GET /api/demo/snapshot` i `POST /api/demo/restore`.

### Dane wyjściowe pokazu

Po starcie panel jest pusty, więc `scripts/dane.sh [--reset]` (Windows: `scripts\dane.ps1 [-Reset]`) ładuje do serwera dane z `data/scenario/dane-demo.json` poleceniem `sz-sim seed`. Domyślnie seeder działa z obrazu Dockera (usługa `seed`, profil `tools`; po zmianie kodu albo pliku przebuduj obraz), a bez Dockera z `SZ_NATIVE=1` (Rust, adres z `SZ_URL`). Seeder niczego nie zleca: nie tworzy zleceń, nie zatwierdza planu, nie odpowiada na oferty i nie rejestruje telefonów, więc przy `--real-drivers-only` potrzeby stoją otwarte, a plan pokazuje je jako nieprzydzielone („Brak kierowcy z telefonem…”), dopóki prawdziwy kierowca nie dostanie roli.

Format (`"format": "sztafeta-dane-demo"`, `"version": 1`; nieznane pola są błędem, a walidacja zbiera wszystkie błędy naraz):

| Pole | Zawartość |
|---|---|
| `ttl_min` | ważność pozycji i utrudnień w minutach (domyślnie 180; demo daje domyślnie 10 min) |
| `needs[]` | `site_id` (placówka z rolą facility, 1–6), `product` (`water`, `food`, `meds`, `fuel`, `blankets`, `generator`), `qty`, `depletes_in_min` (na ile wystarczy, od chwili wczytania), `life_threat`, `via_mesh` (domyślnie wg `mesh.enabled`), `note` (≤ 80 znaków); zgłasza urządzenie demo placówki |
| `positions[]` | `vehicle_id`, `lat`, `lon` (w obszarze scenariusza), `battery_pct`; sygnał z urządzenia demo kierowcy |
| `obstructions[]` | `lat`, `lon` (przyciągane do najbliższego odcinka grafu; most jest odrzucany), `kind` (`blocked`, `flooded`, `bridge_out`, `accident`, `debris`), `passable` (zostaw `false`: `true` to odwołanie), `reporters[]` (numery pojazdów; dwóch zgłaszających daje wiarygodność 0,75 zamiast 0,50) |
| `announcements[]` | `text`, `alarm`; wydaje sztab (`POST /api/announcements`) |
| `stock[]` | `site_id`, `product`, `qty`: stan bezwzględny ustawia sztab (`POST /api/stock`) |
| `mesh` | `enabled` (domyślnie true), `gateway_vehicle` (domyślnie 3): potrzeby z `via_mesh` idą placówka → mieszkaniec → kierowca-brama → serwer jak w kroku 2 scenariusza, więc Topologia ma węzły, krawędzie i liczniki bajtów |

Powtórne uruchomienie nie dubluje danych: pomija potrzebę, gdy ta placówka ma już otwartą potrzebę tego produktu, utrudnienie na tym samym odcinku, komunikat o tym samym tekście i stan magazynu o tej samej wartości; pozycje samochodów tylko odświeża. `--reset` najpierw woła `POST /api/demo/reset` (czysty scenariusz). Na końcu seeder drukuje podsumowanie po polsku i sprawdza je w `GET /api/state` (kod wyjścia ≠ 0, gdy czegoś brakuje).

Procedura przed pokazem: `scripts/demo` (start serwera) → `scripts/dane` → rejestracja prawdziwych telefonów i nadanie im ról w panelu → `scripts/stan zapisz` → testy → `scripts/stan przywroc <plik>`. Prawdziwe są: telefony z rolami i wszystko, co z nich zgłoszono. Pozorne (dane z pliku i scenariusza): potrzeby, pozycje, utrudnienia, komunikaty i stany magazynów z pliku, sześć ciężarówek K1–K6 z kierowcami demo, urządzenia demo placówek, bramy i mieszkańca w Topologii. Pozycje i utrudnienia wygasają po `ttl_min`; po upływie ok. 5 minut bez kontaktu panel oznacza pojazd jako nieaktualny, więc przy dłuższej przerwie uruchom `scripts/dane` ponownie.

## 4. Konspekt prezentacji (5 minut)

| Czas | Slajd | Treść |
|---|---|---|
| 0:00 – 0:35 | **Otwarcie** | 28 kwietnia 2025, Hiszpania i Portugalia: w kilka sekund znika prąd w całym kraju, po kilku godzinach padają stacje bazowe na bateriach. Wrzesień 2024, południe Polski: zalane mosty, odcięte miejscowości. W obu przypadkach pomoc istniała — brakowało informacji, gdzie jest i którędy dojedzie. *(Liczby zweryfikować w źródłach przed prezentacją.)* |
| 0:35 – 1:00 | **Teza** | SZTAFETA: informacja o pomocy dociera tak jak pomoc — przekazywana z rąk do rąk. Telefony mieszkańców i pojazdy floty przenoszą podpisane komunikaty bez internetu. |
| 1:00 – 4:00 | **Demo na żywo** | Scenariusz z sekcji 3. Jedna osoba mówi, druga obsługuje telefony. |
| 4:00 – 4:30 | **Jak to działa** | Jeden diagram: podpisany dziennik zdarzeń → skrót stanu kilkaset bajtów → tylko brakujące zmiany, najważniejsze najpierw. Serwer to jeden plik na laptopie albo Raspberry Pi. |
| 4:30 – 4:50 | **Kryteria** | Tabela: kryterium → co pokazaliśmy (sekcja 6). |
| 4:50 – 5:00 | **Dalej** | Moduł w mObywatelu (13,5 mln użytkowników = gotowa sieć), LoRa w pojazdach, szyfrowanie dla adresatów. |

Przygotowane odpowiedzi na pytania jury:

| Pytanie | Odpowiedź |
|---|---|
| Co, jeśli ktoś ukradnie telefon kierowcy? | Unieważnienie klucza ma najwyższy priorytet w meshu; zdarzenia po wskazanym numerze są odrzucane. |
| Skąd aplikacja wie, kim jestem? | Roli się nie wybiera. Nadaje ją sztab podpisanym nadaniem dla klucza urządzenia; bez nadania telefon jest mieszkańcem. |
| Ile danych to zużywa? | Liczby z pomiaru na ekranie topologii: na łączu, przed kompresją, jako JSON. Kontakt bez zmian to ok. 65–120 B (zależnie od nazw urządzeń). |
| Skąd wiadomo, gdzie jest towar? | Magazynierzy wpisują stany w aplikacji (własny klucz, tylko własny magazyn); serwer prowadzi ewidencję: stan, rezerwacje, dostępne, prognoza. Stany idą prosto na serwer, nigdy przez cudze telefony. Firmy widzą tylko punkt odbioru swoich zleceń. |
| Czy mieszkaniec może zaśmiecić mapę? | Nie ma klucza, więc nie może nic napisać. Jego telefon tylko przenosi komunikaty podpisane przez innych. |
| Co z zegarami bez sieci? | Zegar hybrydowy, a tam gdzie się da, rozstrzyga numer kolejny autora, nie czas. |
| Skalowanie do miasta? | Piszą tylko zweryfikowane konta, więc skrót stanu rośnie z liczbą placówek i kierowców, nie mieszkańców. Podział na regiony. |
| Dlaczego nie LLM? | Planowanie musi działać na laptopie bez sieci i dawać powtarzalny, wytłumaczalny wynik. |
| Co serwer robi, gdy padnie? | Stan jest w dzienniku na dysku; po starcie odtwarza się sam. Telefony w tym czasie działają dalej na swoich kopiach. |
| Co jest atrapą? | SMS i LoRa. Klucze demo są wyprowadzane z frazy. Szyfrowanie adresatów jest zaprojektowane, nie zaimplementowane. |

## 5. README (wymóg regulaminu)

Struktura pliku `README.md` w korzeniu repozytorium:

1. **Jedno zdanie i zrzut ekranu** (panel + telefon + topologia).
2. **Uruchomienie jedną komendą:** `docker compose --profile demo up` (serwer, panel i symulowane telefony — cała ścieżka w przeglądarce bez sprzętu); `docker compose up` dla samego serwera; wariant natywny `cargo run -p sz-server`; adres panelu; instalacja APK.
3. **Diagram architektury** (Mermaid z rozdz. 02).
4. **Jak to działa** w pięciu akapitach: dziennik zdarzeń, synchronizacja, mesh, planista, trasy.
5. **Wykorzystane rozwiązania i technologie** — tabela: technologia, do czego, dlaczego (z rozdz. 01, sekcja 1) oraz lista bibliotek z licencjami i źródeł danych (OpenStreetMap, Protomaps).
6. **Jak spełniamy kryteria** — tabela z sekcji 6.
7. **Testy:** jak uruchomić, co pokrywają, wynik scenariusza E2E.
8. **Co jest atrapą i co dalej** — uczciwie.
9. **Zespół i sposób pracy** (w tym użycie agentów AI przy implementacji).

Dodatkowo `docs/OVERVIEW.md` (przegląd) i `docs/spec/` (ta specyfikacja) jako dokumentacja projektowa.

## 6. Jak spełniamy kryteria

| Kryterium | Waga | Co pokazujemy |
|---|---|---|
| Innowacyjność | 30% | Przeliczanie przyrostowe ALNS z zamrożeniem i karą za zmianę planu; jedno zdanie wyjaśnienia przy każdym przydziale; wiarygodność utrudnień z niezależnych, podpisanych potwierdzeń (odsiewanie fałszywych alarmów); objazd liczony na telefonie offline (dynamiczne ścieżki); prognoza wyczerpania zapasów (symulacja czasu przetrwania); flota jako nośnik danych |
| Odporność | 20% | Brak chmury: serwer to jeden plik w sieci lokalnej; aplikacje działają w pełni offline; mesh telefon–telefon; pokaz w trybie samolotowym; skrót stanu 8 B przy kontakcie bez zmian i wymiana tylko braków; format binarny i kompresja paczek ze wspólnym słownikiem, z licznikiem bajtów na żywo; priorytety transmisji; okna synchronizacji i tryb oszczędny; odtwarzanie po restarcie |
| Praktyczność | 20% | Pełna ścieżka od zgłoszenia do potwierdzonej dostawy na sześciu rolach; pilność z „na ile wystarczy”; ewidencja magazynów („gdzie jest towar”) z rezerwacjami i zlecaniem przewozu firmom; role nadawane przez sztab; publiczna mapa pomocy tylko do odczytu |
| Design | 20% | Minimalistyczny, profesjonalny interfejs operacyjny: jedna czcionka, jeden akcent, ruch tylko tam, gdzie niesie informację; ciemny motyw, kontrast 7:1; główna akcja w 1 dotknięciu (zgłoszenie potrzeby w 3); wiek i źródło przy każdej informacji; wiarygodność jako segmenty ze słowem; kolor nigdy jedynym nośnikiem |
| Kompletność | 10% | Idempotentne łączenie zdarzeń i reguły konfliktów pokryte testami niezależności od kolejności; wektory zgodności Rust ↔ Dart; scenariusz E2E; uruchomienie jedną komendą; uczciwa lista atrap |

# 08 — Panel web

React + TypeScript + Vite, Tailwind v4, MapLibre GL JS. Trzy osobne aplikacje dla trzech aktorów: **Sztab centralny**, **Spedycja**, **Topologia sieci**. Każda jest osobnym budowaniem Vite, ma własny port i własną tożsamość wizualną, a wspólny jest kod (`api/`, `store/`, `ui/`, `map/`, `views/`). Zbudowane aplikacje podaje `sz-server`.

## Podział na aplikacje

| Aplikacja | Wynik budowania | Flaga serwera (zmienna) | Domyślnie | Adres | Nagłówek | Akcent |
|---|---|---|---|---|---|---|
| Sztab centralny | `web/dist/sztab/` | `--listen` (`SZ_LISTEN`) | `0.0.0.0:8080` | `http://localhost:8080/` | ARKA · Sztab centralny | niebieski |
| Spedycja | `web/dist/spedycja/` | `--listen-dispatch` (`SZ_LISTEN_DISPATCH`) | `0.0.0.0:8081` | `http://localhost:8081/` | ARKA · Spedycja | morski (teal) |
| Topologia (na projektor) oraz strona deweloperska `/wzornik` | `web/dist/topologia/` | `--listen-topology` (`SZ_LISTEN_TOPOLOGY`) | `0.0.0.0:8082` | `http://localhost:8082/` | ARKA · Topologia sieci | fioletowy |

Uzasadnienie:

- Osobne systemy dla osobnych aktorów: sztab, firma przewozowa i widownia pokazu to inni użytkownicy z innymi zadaniami. Nie ma wspólnej nawigacji między aplikacjami.
- Stanowisko wynika z aplikacji: Sztab zawsze działa jako `hq`; Spedycja jako firma wybrana raz na ekranie startowym (uproszczenie demo, bez zmian).
- Wspólna rodzina wizualna (te same tokeny i komponenty), własna tożsamość każdej aplikacji: nazwa w nagłówku, kolor akcentu, tytuł karty, favicon. Morski i fioletowy wybrano, bo bursztyn i zieleń już znaczą „ostrzeżenie” i „OK”.
- Każdy port udostępnia pełne API (`/api/*`, `/v1/*`, WebSocket) i `/data/*`; różni się tylko aplikacja statyczna. Telefony łączą się nadal z portem 8080. Brak uwierzytelniania: podział na porty rozdziela systemy dla ich użytkowników, nie jest kontrolą dostępu.
- `--web` wskazuje korzeń (`web/dist`, w obrazie `/app/web/dist`); serwer wybiera podkatalog zależnie od portu.
- `npm run build` w `web/` buduje wszystkie trzy; `npm run dev`, `dev:spedycja`, `dev:topologia` uruchamiają serwery deweloperskie na portach 5173, 5174, 5175.

## 1. Dane

- Jeden magazyn stanu (`store/`, wspólny kod; każda aplikacja ma własną instancję): łączy się z `GET /api/ws`, trzyma ostatni `State` i listę ostatnich `Hop`. Widoki tylko czytają magazyn i wywołują funkcje poleceń z `api/`.
- Tryb wzorcowy: `?mock=1` ładuje `mocks/state.json` i odtwarza `mocks/hops.json`. Na nim powstają widoki, zanim serwer jest gotowy.
- **Utrata serwera:** baner „Brak połączenia z serwerem — dane sprzed N min”, przyciski poleceń wyłączone, automatyczne wznawianie połączenia. Ostatni stan zostaje w `localStorage`, więc odświeżenie strony nie daje pustego ekranu.
- Czas „teraz” do odliczań: `State.now_ms` skorygowany o zegar przeglądarki.

## 2. Zasady wizualne

Ten sam kierunek wizualny i te same tokeny co w aplikacji mobilnej (rozdz. 07, sekcja 5 — w tym lista zaplanowanych efektownych momentów i lista rzeczy, których nie robimy): ciemne tło, kontrast 7:1, pilność kolorem z ikoną i słowem, `AgeTag` przy każdej informacji, `CredibilityBar` przy utrudnieniach. Dodatkowo:

- gęsty układ operacyjny na ekran 1920 × 1080; widok topologii czytelny z 10 metrów (projektor);
- liczby o stałej szerokości; odliczania aktualizowane co sekundę;
- jedna akcja główna w każdym wierszu listy, zawsze w tym samym miejscu (prawa krawędź);
- każda zmiana wywołana przez system (nie przez użytkownika) pojawia się też w kanale zdarzeń, żeby nic nie „przeskakiwało” bez wyjaśnienia.

## 3. Aplikacja Sztab centralny

Układ trzykolumnowy, bez przełączania zakładek dla głównej ścieżki.

| Obszar | Zawartość | Akcja | Kliknięcia |
|---|---|---|---|
| **Lewa: Potrzeby** | Lista posortowana automatycznie po pilności. Wiersz: placówka, produkt i ilość, **odliczanie „zostało 1 h 40 min”**, klasa pilności, `AgeTag`, stan (otwarta, zlecona). | wskazanie na mapie | 1 |
| **Środek: Mapa** | Punkty, pojazdy (z czasem od kontaktu), trasy planu, utrudnienia. Kliknięcie w mapę: „Zgłoś utrudnienie tutaj”. | zgłoszenie utrudnienia przez sztab | 2 |
| **Prawa góra: Podpowiedź planu** | Pozycje czekające na decyzję: „Woda 2 j.ł. → Szpital Praski, z W2, **K3 (SpedPol)**” + zdanie wyjaśnienia + czas dostawy i ewentualne spóźnienie. Znacznik zmiany: nowe, bez zmian, przeniesione. Czas i liczba iteracji planisty. | **Zatwierdź** przy pozycji / **Zatwierdź wszystkie** | 1 |
| **Prawa dół: Zlecenia w toku** | Stan każdego zlecenia jako oś: oferta → spedytor → kierowca → odebrano → dostarczono → potwierdzono. „Oczekuje na potwierdzenie kierowcy 3 min”. | **Zdubluj** (gdy `can_duplicate`), Anuluj | 1 |
| **Dolny pasek: Magazyny i prognoza** | Dla każdego magazynu i produktu: stan, zarezerwowane, dostępne, mini-wykres prognozy, alert z podpowiedzią („W2: woda za ok. 9 h. Najbliższy zapas: W5”). Prognozy placówek z najbliższym terminem. | korekta stanu | 2 |
| **Kanał zdarzeń** (wysuwany) | „TransMaz odmówił Z-12 → oferta dla SpedPol (K3): …”, odrzucone fałszywki, alerty prognozy | — | — |

**Magazyny — pełny widok** (zakładka obok mapy): tabela produkt × magazyn odpowiadająca na pytanie „gdzie jest towar”. Komórka: dostępne (duża liczba), zarezerwowane, stan, `AgeTag`, mini-wykres prognozy. Sortowanie po produkcie albo po czasie do wyczerpania.

| Akcja | Przebieg | Kliknięcia |
|---|---|---|
| **Zleć przewóz** | produkt, ilość, cel → lista magazynów z towarem posortowana czasem dojazdu (podpowiedź zaznaczona) → **Zleć** → oferta do firmy | 3 |
| **Zleć przesunięcie** | z alertu prognozy: „W2: woda za ok. 9 h. Najbliższy zapas: W5” → **Zleć przesunięcie** | 1 |
| Korekta stanu / przyjęcie towaru | kliknięcie w komórkę → nowa wartość → Zapisz | 2 |

**Urządzenia czekające na rolę** (lista w menu, z licznikiem): kod urządzenia, etykieta, czas prośby → wybór roli i podmiotu → **Nadaj**. Zakres „powinno być”; w demo telefony są aktywowane wcześniej.

Działania rzadsze (status punktu bez konta, komunikat do mieszkańców, unieważnienie klucza) są w menu „Więcej”, każde jako krótki formularz.

**Nieprzydzielone:** pozycje, których planista nie umieścił, są widoczne na górze podpowiedzi z powodem („Brak towaru w magazynach”).

**Szacowana pozycja (pojazd bez kontaktu).** Gdy kontakt z pojazdem jest starszy niż 5 min (próg `useVehicleContact`) i pojazd ma `route`, mapa obok wyszarzonej ostatniej pozycji pokazuje znacznik „oszacowanie” (obrys przerywany) na linii trasy, cienki okrąg niepewności i przerywany odcinek trasy od ostatniej pozycji; lista floty dopisuje „Ostatni kontakt … temu · szacunkowo … dalej na trasie”. Obliczenie (`web/src/map/estimate.ts`): ostatnia pozycja jest rzutowana na `Vehicle.route`, a pojazd „jedzie” wzdłuż linii przez czas od `pos.info.at_ms`, nie dalej niż koniec trasy; prędkość = długość linii planu / (ETA ostatniego przystanku z `plan.routes` − `plan.computed_at_ms`), obcięta do 10–80 km/h, a bez planu stała 30 km/h (jak w `sz-domain::forecast`); postojów na przystankach nie modelujemy, a przy ostatniej pozycji dalej niż 1 km od trasy szacunku nie pokazujemy; promień = 20% przejechanego dystansu, nie mniej niż 150 m i nie więcej niż 3 km.

## 4. Aplikacja Spedycja

Stanowisko (firma) ustawiane raz na ekranie startowym aplikacji — uproszczenie demo. Docelowo wynika z logowania i roli nadanej przez sztab; operator nie wybiera sobie firmy.

| Obszar | Zawartość | Akcja | Kliknięcia |
|---|---|---|---|
| **Oferty** | Karty ofert dla tej firmy: zlecenie, trasa magazyn → placówka, wskazany pojazd, wyjaśnienie, **pasek odliczania** do wygaśnięcia. Krytyczne na górze. | **Akceptuj** / **Odrzuć** | 1 |
| **Flota** | Pojazdy firmy: kierowca, kolejka (potwierdzone), oczekujące propozycje, **czas od ostatniego kontaktu**, przełącznik dostępności w puli. | zmiana dostępności | 1 |
| **Mapa** | Pojazdy firmy, ich trasy, utrudnienia. | — | — |

Oferta, która wygasła, zostaje na liście przez 30 s jako „Wygasła — przekazana dalej”, żeby spedytor wiedział, co się stało.

## 5. Aplikacja Topologia (projektor)

Cel: w kilka sekund pokazać jury, że dane naprawdę skaczą między urządzeniami i ile ważą.

- **Węzły:** urządzenia z `State.devices` i raportów przeskoków. Układ stały, od lewej: placówki → mieszkańcy → kierowcy/bramy → serwer. Każdy węzeł ma etykietę i ikonę roli.
- **Krawędzie:** pojawiają się po pierwszym przeskoku; styl zależy od transportu (mesh przerywana, HTTP ciągła).
- **Animacja:** każdy `Hop` to punkt lecący po krawędzi z etykietą „`NeedReported` · 105 B”. Przeskoki odtwarzane w kolejności `at_ms`, z odstępem co najmniej 600 ms, żeby łańcuch placówka → mieszkaniec → brama → serwer był czytelny.
- **Fałszywka:** odrzucony komunikat leci na czerwono i odbija się od węzła z napisem „Odrzucono: nieważny podpis”.
- **Liczniki:** trzy liczby obok siebie — **na łączu** (po kompresji), przed kompresją, odpowiednik w JSON — z procentem oszczędności; liczba zdarzeń; liczba odrzuconych; liczba kontaktów zakończonych samym skrótem stanu („bez zmian: 80 B”).
- **Oś czasu na dole:** ostatnie 10 przeskoków jako tekst.

Aplikacja nie ma żadnych akcji poza „Wyczyść”.

## 6. Struktura kodu

```
web/src/
  api/        types.ts (kopia rozdz. 05), commands.ts
  store/      połączenie WS, tryb wzorcowy, zegar
  ui/         Button, Badge, AgeTag, UrgencyTag, CredibilityBar, Countdown, Panel, Sparkline
  map/        MapView (MapLibre + PMTiles), warstwy: punkty, pojazdy, trasy, utrudnienia
  shell/      wspólny nagłówek aplikacji (nazwa, akcent, stan połączenia)
  views/hq/  views/dispatcher/  views/topology/
  mocks/      state.json, hops.json
web/apps/<id>/   punkt wejścia każdej aplikacji: sztab, spedycja, topologia
```

`ui/`, `map/`, `store/` i `api/` są wspólne dla wszystkich aplikacji. Widoki nie definiują własnych kolorów ani przycisków.

# 08 — Panel web

React + TypeScript + Vite, Tailwind v4, MapLibre GL JS. Trzy widoki pod jednym adresem: **Sztab** (`/`), **Spedytor** (`/spedytor`), **Topologia** (`/topologia`). Zbudowany panel podaje `sz-server`.

## 1. Dane

- Jeden magazyn stanu (`store/`): łączy się z `GET /api/ws`, trzyma ostatni `State` i listę ostatnich `Hop`. Widoki tylko czytają magazyn i wywołują funkcje poleceń z `api/`.
- Tryb wzorcowy: `?mock=1` ładuje `mocks/state.json` i odtwarza `mocks/hops.json`. Na nim powstają widoki, zanim serwer jest gotowy.
- **Utrata serwera:** baner „Brak połączenia z serwerem — dane sprzed N min”, przyciski poleceń wyłączone, automatyczne wznawianie połączenia. Ostatni stan zostaje w `localStorage`, więc odświeżenie strony nie daje pustego ekranu.
- Czas „teraz” do odliczań: `State.now_ms` skorygowany o zegar przeglądarki.

## 2. Zasady wizualne

Te same tokeny co w aplikacji mobilnej (rozdz. 07, sekcja 5): ciemne tło, kontrast 7:1, pilność kolorem z ikoną i słowem, `AgeTag` przy każdej informacji, `CredibilityBar` przy utrudnieniach. Dodatkowo:

- gęsty układ operacyjny na ekran 1920 × 1080; widok topologii czytelny z 10 metrów (projektor);
- liczby o stałej szerokości; odliczania aktualizowane co sekundę;
- jedna akcja główna w każdym wierszu listy, zawsze w tym samym miejscu (prawa krawędź);
- każda zmiana wywołana przez system (nie przez użytkownika) pojawia się też w kanale zdarzeń, żeby nic nie „przeskakiwało” bez wyjaśnienia.

## 3. Widok sztabu

Układ trzykolumnowy, bez przełączania zakładek dla głównej ścieżki.

| Obszar | Zawartość | Akcja | Kliknięcia |
|---|---|---|---|
| **Lewa: Potrzeby** | Lista posortowana automatycznie po pilności. Wiersz: placówka, produkt i ilość, **odliczanie „zostało 1 h 40 min”**, klasa pilności, `AgeTag`, stan (otwarta, zlecona). | wskazanie na mapie | 1 |
| **Środek: Mapa** | Punkty, pojazdy (z czasem od kontaktu), trasy planu, utrudnienia. Kliknięcie w mapę: „Zgłoś utrudnienie tutaj”. | zgłoszenie utrudnienia przez sztab | 2 |
| **Prawa góra: Podpowiedź planu** | Pozycje czekające na decyzję: „Woda 2 j.ł. → Szpital Praski, z W2, **K3 (SpedPol)**” + zdanie wyjaśnienia + czas dostawy i ewentualne spóźnienie. Znacznik zmiany: nowe, bez zmian, przeniesione. Czas i liczba iteracji planisty. | **Zatwierdź** przy pozycji / **Zatwierdź wszystkie** | 1 |
| **Prawa dół: Zlecenia w toku** | Stan każdego zlecenia jako oś: oferta → spedytor → kierowca → odebrano → dostarczono → potwierdzono. „Oczekuje na potwierdzenie kierowcy 3 min”. | **Zdubluj** (gdy `can_duplicate`), Anuluj | 1 |
| **Dolny pasek: Magazyny i prognoza** | Dla każdego magazynu i produktu: stan, zarezerwowane, dostępne, mini-wykres prognozy, alert z podpowiedzią („W2: woda za ok. 9 h. Najbliższy zapas: W5”). Prognozy placówek z najbliższym terminem. | korekta stanu | 2 |
| **Kanał zdarzeń** (wysuwany) | „TransMaz odmówił Z-12 → oferta dla SpedPol (K3): …”, odrzucone fałszywki, alerty prognozy | — | — |

Działania rzadsze (zlecenie ręczne, status punktu bez konta, komunikat do mieszkańców, unieważnienie klucza) są w menu „Więcej”, każde jako krótki formularz.

**Nieprzydzielone:** pozycje, których planista nie umieścił, są widoczne na górze podpowiedzi z powodem („Brak towaru w magazynach”).

## 4. Widok spedytora

Wybór firmy w nagłówku (lista ze scenariusza).

| Obszar | Zawartość | Akcja | Kliknięcia |
|---|---|---|---|
| **Oferty** | Karty ofert dla tej firmy: zlecenie, trasa magazyn → placówka, wskazany pojazd, wyjaśnienie, **pasek odliczania** do wygaśnięcia. Krytyczne na górze. | **Akceptuj** / **Odrzuć** | 1 |
| **Flota** | Pojazdy firmy: kierowca, kolejka (potwierdzone), oczekujące propozycje, **czas od ostatniego kontaktu**, przełącznik dostępności w puli. | zmiana dostępności | 1 |
| **Mapa** | Pojazdy firmy, ich trasy, utrudnienia. | — | — |

Oferta, która wygasła, zostaje na liście przez 30 s jako „Wygasła — przekazana dalej”, żeby spedytor wiedział, co się stało.

## 5. Widok topologii (projektor)

Cel: w kilka sekund pokazać jury, że dane naprawdę skaczą między urządzeniami i ile ważą.

- **Węzły:** urządzenia z `State.devices` i raportów przeskoków. Układ stały, od lewej: placówki → mieszkańcy → kierowcy/bramy → serwer. Każdy węzeł ma etykietę i ikonę roli.
- **Krawędzie:** pojawiają się po pierwszym przeskoku; styl zależy od transportu (mesh przerywana, HTTP ciągła).
- **Animacja:** każdy `Hop` to punkt lecący po krawędzi z etykietą „`NeedReported` · 105 B”. Przeskoki odtwarzane w kolejności `at_ms`, z odstępem co najmniej 600 ms, żeby łańcuch placówka → mieszkaniec → brama → serwer był czytelny.
- **Fałszywka:** odrzucony komunikat leci na czerwono i odbija się od węzła z napisem „Odrzucono: nieważny podpis”.
- **Liczniki:** bajty przesłane w tej sesji, liczba zdarzeń, „odpowiednik w JSON” i procent oszczędności, liczba odrzuconych.
- **Oś czasu na dole:** ostatnie 10 przeskoków jako tekst.

Widok nie ma żadnych akcji poza „Wyczyść”.

## 6. Struktura kodu

```
web/src/
  api/        types.ts (kopia rozdz. 05), commands.ts
  store/      połączenie WS, tryb wzorcowy, zegar
  ui/         Button, Badge, AgeTag, UrgencyTag, CredibilityBar, Countdown, Panel, Sparkline
  map/        MapView (MapLibre + PMTiles), warstwy: punkty, pojazdy, trasy, utrudnienia
  views/hq/  views/dispatcher/  views/topology/
  mocks/      state.json, hops.json
```

`ui/`, `map/`, `store/` i `api/` powstają w fali 0. Widoki nie definiują własnych kolorów ani przycisków.

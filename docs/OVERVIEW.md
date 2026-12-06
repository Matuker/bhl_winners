# SZTAFETA — przegląd w jednym dokumencie

BEST Hacking League 2026, kategoria Software, temat „Cyfrowa Tarcza: Systemy Odporne na Kryzys”. Ten dokument streszcza specyfikację z [`docs/spec/`](spec/README.md). Czyta się go w 10 minut.

## Co budujemy

System, który utrzymuje przepływ informacji między placówkami pomocy, sztabem, firmami transportowymi, kierowcami i mieszkańcami, gdy nie ma internetu ani sieci komórkowej. Placówka zgłasza, czego jej brakuje i na ile jej wystarczy. Sztab wie, w którym magazynie jest towar, i dostaje gotową podpowiedź, która firma ma go zawieźć i dlaczego. Kierowca jedzie trasą, która omija zgłoszone blokady. Mieszkaniec widzi, gdzie jest pomoc.

Komunikaty podróżują jak pałeczka w sztafecie: z telefonu na telefon, także w pojazdach floty, aż trafią na urządzenie, które widzi serwer sztabu.

## Z czego się składa

```mermaid
flowchart LR
  subgraph Teren["Teren — telefony w trybie samolotowym"]
    P["Placówka"] <-- "Bluetooth" --> M["Mieszkaniec<br/>(tylko czyta i przenosi)"]
    M <-- "Bluetooth" --> K["Kierowca"]
  end
  subgraph Sztab["Sztab — laptop w sieci lokalnej"]
    S["Serwer<br/>(Rust, jeden plik, kontener)"] --- PL["Planista ALNS"]
    S --- EW["Ewidencja magazynów"]
    S --- W["Panel web (3 aplikacje):<br/>sztab · spedycja · topologia"]
  end
  K <-- "brama: każdy telefon,<br/>który widzi serwer" --> S
```

| Część | Technologia | Rola |
|---|---|---|
| Aplikacja mobilna | Flutter (Android), jedna aplikacja | Kierowca, placówka, magazynier, mieszkaniec. Działa w pełni na danych lokalnych. Widok zależy od roli nadanej przez sztab. |
| Serwer | Rust (axum), SQLite, kontener | Źródło prawdy dla zleceń, ewidencja magazynów, planista, cykl ofert. Bez chmury: laptop albo Raspberry Pi. |
| Panel web | React + TypeScript | Trzy osobne aplikacje na osobnych portach: Sztab centralny (8080), Spedycja (8081) i Topologia na projektor (8082). |
| Symulator | Rust, kontener | Udaje telefony tym samym kodem; testy end-to-end i pokaz bez sprzętu. |

**Uruchamianie w kontenerach.** `docker compose --profile demo up` stawia serwer, panel i symulowane telefony, więc całą ścieżkę widać w przeglądarce bez żadnego sprzętu. W kontenerach biegną też testy na bramkach, generowanie kodu ze schematu i budowanie danych map. Poza kontenerem zostaje tylko to, co wymaga telefonu, oraz codzienna pętla pracy agentów (Docker ma tu ok. 8 GB RAM, za mało na 12 równoległych kompilacji).

## Sześć pomysłów, na których stoi projekt

**1. Wszystko jest podpisanym zdarzeniem.** Każda zmiana (zgłoszenie potrzeby, status punktu, potwierdzenie kierowcy) to mały komunikat podpisany kluczem autora i dopisany do jego dziennika. Urządzenia wymieniają zdarzenia, których druga strona nie ma. Historia, synchronizacja i odtwarzanie po restarcie to jeden mechanizm. Fałszywka bez ważnego podpisu nie jest wyświetlana ani przekazywana dalej.

**2. Każdy bajt się liczy.** Przy kontakcie urządzenia wymieniają najpierw 8-bajtowy skrót stanu; jeśli jest równy, kończą po ok. 80 bajtach. W przeciwnym razie idą wyłącznie brakujące zdarzenia, najważniejsze najpierw, w paczkach kompresowanych ze wspólnym słownikiem. Zgłoszenie potrzeby waży ok. 105 bajtów. Trasy i zdania wyjaśnień nie są przesyłane wcale: telefon liczy je sam. Na ekranie widać trzy liczby: na łączu, przed kompresją i ile zająłby JSON.

**3. Kolejka kierowcy zmienia się tylko po jego potwierdzeniu.** Sztab i planista wysyłają propozycje. Dopóki kierowca nie dotknie „Przyjmij”, jego kolejka jest taka, jaką zna, a panel pokazuje „oczekuje na potwierdzenie”. Dotyczy to też anulowania i objazdów.

**4. Planista, który nie burzy planu, i ewidencja, która wie, gdzie jest towar.** Magazynierzy wpisują stany w aplikacji, a serwer prowadzi ewidencję: ile jest, ile zarezerwowane, na ile wystarczy. Stany idą prosto na serwer, nigdy przez cudze telefony. Pilność potrzeb wynika z „na ile wystarczy” i rośnie z czasem. Algorytm ALNS wybiera magazyn i pojazd, a oferta idzie do firmy. Gdy firma odmawia albo milczy, przeliczane jest tylko to, co odpadło. Przy każdym przydziale jest jedno zdanie wyjaśnienia, np. „K3: 12 min szybciej niż K5, zlecenie krytyczne”.

**5. Graf drogowy w telefonie.** Kierowca zgłasza utrudnienie jednym dotknięciem. Wiarygodność rośnie z potwierdzeniami od różnych, zweryfikowanych autorów i wygasa z czasem. Telefon sam liczy objazd z lokalnego grafu ulic (ok. 1 MB), więc działa to bez serwera.

**6. Roli się nie wybiera.** Rolę nadaje sztab podpisanym nadaniem dla klucza urządzenia. Bez nadania telefon jest mieszkańcem: czyta mapę i przenosi cudze komunikaty, ale nie może niczego napisać. W demo telefony są przygotowane wcześniej; w aplikacji nie ma przełącznika ról.

## Ścieżka od zgłoszenia do dostawy

```mermaid
sequenceDiagram
  participant P as Placówka
  participant T as Telefony w pobliżu
  participant S as Serwer i sztab
  participant F as Spedytor
  participant K as Kierowca
  P->>T: „Woda, wystarczy na 2 h” (podpisane, 105 B)
  T->>S: Bluetooth, potem brama
  S->>S: gdzie jest towar? planista: kto, skąd, dlaczego
  S->>F: oferta z licznikiem czasu
  F-->>S: odmowa → przeliczenie tylko tego zlecenia
  F->>S: akceptacja (inna firma)
  S->>K: propozycja z wyjaśnieniem
  K->>S: „Przyjmij” → dopiero teraz w kolejce
  K->>P: dostawa (trasa omija zgłoszone blokady)
  P->>S: potwierdzenie odbioru → zamknięte
```

## Role

| Rola | Aplikacja | Najważniejsza akcja | Dotknięcia |
|---|---|---|---|
| Sztab | panel web | zatwierdzenie podpowiedzi planu; „Zleć przewóz” | 1–3 |
| Spedytor | panel web | akceptacja albo odrzucenie oferty | 1 |
| Kierowca | mobilna | przyjęcie propozycji; zgłoszenie utrudnienia; odebrano/dostarczono | 1 |
| Placówka | mobilna | zmiana statusu (1); zgłoszenie potrzeby (3) | 1–3 |
| Magazynier | mobilna | wpisanie stanu swojego magazynu | 1–2 |
| Mieszkaniec | mobilna | tylko czyta; telefon przenosi dane | 0 |

## Wygląd

Minimalistyczny, profesjonalny interfejs operacyjny: ciemny, jedna czcionka, jeden kolor akcentu, płaskie powierzchnie. Efekt bierze się z kilku zaplanowanych momentów, w których ruch coś znaczy: komunikaty lecące między urządzeniami z licznikiem bajtów, plan, w którym po odmowie przesuwa się jedna pozycja, objazd rysujący się wzdłuż ulic, odliczania. Bez gradientów, efektu szkła, emoji i ozdobników. Każda informacja ma wiek i źródło („12 min · mesh”).

## Co zobaczy jury

1. Telefony przechodzą w **tryb samolotowy** na oczach jury. Placówka zgłasza potrzebę; na projektorze komunikat skacze między urządzeniami z licznikiem bajtów.
2. Sztab widzi, w którym magazynie jest towar, i zatwierdza podpowiedź jednym kliknięciem.
3. Firma odrzuca ofertę; po kilku sekundach jest nowy przydział z wyjaśnieniem, a reszta planu stoi w miejscu.
4. Kierowca przyjmuje zadanie; dopiero wtedy zmienia się jego kolejka.
5. Zgłoszenie blokady mostu; telefon proponuje objazd.
6. Wstrzyknięta fałszywka zostaje odrzucona przez telefony.
7. Dostawa, potwierdzenie, nowy status na telefonie mieszkańca, prognoza wyczerpania magazynu.

## Jak to zbudujemy w 4 godziny

Kod piszą równolegle subagenci, orkiestrator pilnuje kontraktów i scala.

| Fala | Czas | Co powstaje | Ilu agentów naraz |
|---|---|---|---|
| 0 | 0:00 – 0:45 | Kontrakty (schemat, sygnatury, dane wzorcowe), trzy szkielety, kontenery, graf i kafle Warszawy, próbny APK dla Bluetooth | 1, potem 6 |
| 1 | 0:45 – 2:00 | 18 niezależnych modułów: rdzeń w Rust i Dart, planista, routing, transporty, ekrany i widoki na danych wzorcowych | do 12 |
| 2 | 1:50 – 3:00 | Składanie: orkiestracja serwera z ewidencją magazynów, symulator, silnik synchronizacji w aplikacji, panel na prawdziwym serwerze, testy end-to-end | 7 |
| 3 | 3:00 – 4:00 | Integracja na telefonach, poprawki, zamrożenie o 3:15, dwie próby pokazu | według potrzeb |

Dlaczego to się nie rozsypie przy scalaniu:

- **Kontrakty są zamrożone przed startem tłumu** i zmienia je tylko orkiestrator.
- **Każda paczka ma własne katalogi** i własną gałąź; nikt nie edytuje cudzych plików.
- **Ekrany powstają na danych wzorcowych**, a rdzeń jest sprawdzany wektorami, które Rust generuje, a Dart musi odtworzyć co do bajta.
- **Każda paczka ma swój potok:** implementacja → recenzja przez innego agenta → testy napisane po oddaniu przez jeszcze innego → poprawki → scalenie.
- **Symulator zastępuje telefony**, więc cała ścieżka jest testowana automatycznie, zanim ktokolwiek weźmie telefon do ręki.

Kiedy będziesz potrzebny:

| Kiedy | Po co | Ile |
|---|---|---|
| T+0:45 | akceptacja wzornika komponentów (telefon i panel) | 2 min |
| T+0:50 | próba Bluetooth w trybie samolotowym na dwóch telefonach | 15 min |
| T+2:30 | łańcuch trzech telefonów na pełnej aplikacji | 15 min |
| T+3:45 | dwie próby pokazu | 15 min |

## Punkty decyzyjne zamiast planów B

Żadne odejście od planu A nie dzieje się automatycznie. Gdy coś nie działa, orkiestrator wstrzymuje tę jedną ścieżkę, pokazuje stan i warianty z kosztem, a wybierasz Ty; reszta pracy idzie dalej.

| Temat | Plan A | O co mogę zapytać |
|---|---|---|
| Mesh w pokazie | Nearby po Bluetooth w trybie samolotowym | więcej czasu na naprawę albo sieć lokalna bez internetu (telefony nadal w trybie samolotowym, z Wi-Fi) |
| Kompresja | DEFLATE ze wspólnym słownikiem | kompresja bez słownika |
| Mapa w aplikacji | kafle wektorowe | mapa schematyczna z grafu jako domyślna |
| Serwer na scenie | kontener | natywny plik |
| Awaria na scenie | pokaz na żywo | fragment z nagrania albo symulatora |

## Czego świadomie nie robimy

- SMS i LoRa: atrapy i slajd.
- Szyfrowanie zleceń dla adresatów: zaprojektowane, nie zaimplementowane. Stany magazynów i oferty w ogóle nie opuszczają serwera.
- Moduł mObywatela i osobne dystrybucje aplikacji (publiczna, floty): propozycja wdrożeniowa.
- Jeden podpis na ciąg zdarzeń autora (mocniejsza oszczędność transferu): opisany jako kolejny krok.

## Decyzje podjęte 5.12

| Temat | Decyzja |
|---|---|
| Specyfikacja | zaakceptowana; rozdział 09 jest planem wykonawczym |
| Role w aplikacji | jedna aplikacja, rola wyłącznie z nadania sztabu |
| Stan magazynów | osobna rola magazyniera z własnym kluczem |
| Kompresja | skrót stanu, DEFLATE ze słownikiem, kody wyjaśnień; jeden podpis na ciąg zdarzeń odłożony |
| Plany B | tylko po pytaniu do człowieka |
| Pokaz | tryb samolotowy obowiązkowy |
| Kontenery | podstawowy sposób uruchamiania i bramek; pętla agentów natywna |
| Docker, commity | pełny dostęp w kontenerach repo; commity samodzielnie, push po zgodzie |

Przyjęte bez sprzeciwu (do zmiany w każdej chwili): Rust na backendzie, automatyczna ponowna oferta po odmowie, recenzja paczek krytycznych mocniejszym modelem, centrum Warszawy jako miasto demo.

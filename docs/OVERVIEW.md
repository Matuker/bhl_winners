# SZTAFETA — przegląd w jednym dokumencie

BEST Hacking League 2026, kategoria Software, temat „Cyfrowa Tarcza: Systemy Odporne na Kryzys”. Ten dokument streszcza specyfikację z [`docs/spec/`](spec/README.md). Czyta się go w 10 minut.

## Co budujemy

System, który utrzymuje przepływ informacji między placówkami pomocy, sztabem, firmami transportowymi, kierowcami i mieszkańcami, gdy nie ma internetu ani sieci komórkowej. Placówka zgłasza, czego jej brakuje i na ile jej wystarczy. Sztab dostaje gotową podpowiedź, kto ma to zawieźć i dlaczego. Kierowca jedzie trasą, która omija zgłoszone blokady. Mieszkaniec widzi, gdzie jest pomoc.

Komunikaty podróżują jak pałeczka w sztafecie: z telefonu na telefon, także w pojazdach floty, aż trafią na urządzenie, które widzi serwer sztabu.

## Z czego się składa

```mermaid
flowchart LR
  subgraph Teren["Teren — bez internetu"]
    P["Placówka"] <-- mesh --> M["Mieszkaniec<br/>(tylko czyta i przenosi)"]
    M <-- mesh --> K["Kierowca"]
  end
  subgraph Sztab["Sztab — laptop w sieci lokalnej"]
    S["Serwer<br/>(Rust, jeden plik)"] --- PL["Planista ALNS"]
    S --- W["Panel web:<br/>sztab · spedytor · topologia"]
  end
  K <-- "brama: każdy telefon,<br/>który widzi serwer" --> S
```

| Część | Technologia | Rola |
|---|---|---|
| Aplikacja mobilna | Flutter (Android), jedna aplikacja z wyborem roli | Kierowca, placówka, mieszkaniec. Działa w pełni na danych lokalnych. |
| Serwer | Rust (axum), SQLite | Źródło prawdy dla zleceń, planista, cykl ofert. Bez chmury: laptop albo Raspberry Pi. |
| Panel web | React + TypeScript | Sztab, spedytor i widok topologii na projektor. |
| Symulator | Rust | Udaje telefony tym samym kodem; testy end-to-end i zapasowe demo. |

**Uruchamianie w kontenerach.** `docker compose --profile demo up` stawia serwer, panel i symulowane telefony, więc całą ścieżkę widać w przeglądarce bez żadnego sprzętu. W kontenerach biegną też testy na bramkach, generowanie kodu ze schematu i budowanie danych map. Poza kontenerem zostaje tylko to, co wymaga telefonu, oraz codzienna pętla pracy agentów (Docker ma tu ok. 8 GB RAM, za mało na 12 równoległych kompilacji).

## Pięć pomysłów, na których stoi projekt

**1. Wszystko jest podpisanym zdarzeniem.** Każda zmiana (zgłoszenie potrzeby, status punktu, potwierdzenie kierowcy) to mały komunikat podpisany kluczem autora i dopisany do jego dziennika. Urządzenia wymieniają zdarzenia, których druga strona nie ma. Historia, synchronizacja i odtwarzanie po restarcie to jeden mechanizm. Fałszywka bez ważnego podpisu nie jest wyświetlana ani przekazywana dalej.

**2. Najpierw skrót, potem tylko braki, najważniejsze najpierw.** Przy kontakcie urządzenia wymieniają skrót stanu (kilkaset bajtów: „od autora X mam zdarzenia 1–42”), a potem wyłącznie brakujące zdarzenia w kolejności priorytetów: zagrożenie życia i klucze, zlecenia, utrudnienia, dostępność punktów, czat. Zgłoszenie potrzeby waży ok. 105 bajtów. Zerwanie połączenia w dowolnej chwili niczego nie psuje.

**3. Kolejka kierowcy zmienia się tylko po jego potwierdzeniu.** Sztab i planista wysyłają propozycje. Dopóki kierowca nie dotknie „Przyjmij”, jego kolejka jest taka, jaką zna, a panel pokazuje „oczekuje na potwierdzenie”. Dotyczy to też anulowania i objazdów.

**4. Planista, który nie burzy planu.** Pilność wynika z „na ile wystarczy” i rośnie z czasem. Algorytm ALNS przydziela zlecenia pojazdom. Gdy firma odmawia albo milczy, przelicza tylko to, co odpadło: zaakceptowane przydziały są zamrożone, a każda zmiana reszty kosztuje. Przy każdym przydziale jest jedno zdanie wyjaśnienia, np. „K3: 12 min szybciej niż K5, zlecenie krytyczne”.

**5. Graf drogowy w telefonie.** Kierowca zgłasza utrudnienie jednym dotknięciem. Wiarygodność rośnie z potwierdzeniami od różnych, zweryfikowanych autorów i wygasa z czasem. Telefon sam liczy objazd z lokalnego grafu ulic (ok. 1 MB), więc działa to bez serwera.

## Ścieżka od zgłoszenia do dostawy

```mermaid
sequenceDiagram
  participant P as Placówka
  participant T as Telefony w pobliżu
  participant S as Serwer i sztab
  participant F as Spedytor
  participant K as Kierowca
  P->>T: „Woda, wystarczy na 2 h” (podpisane, 105 B)
  T->>S: mesh, potem brama
  S->>S: planista: kto, skąd, dlaczego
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
| Sztab | panel web | zatwierdzenie podpowiedzi planu | 1 |
| Spedytor | panel web | akceptacja albo odrzucenie oferty | 1 |
| Kierowca | mobilna | przyjęcie propozycji; zgłoszenie utrudnienia; odebrano/dostarczono | 1 |
| Placówka | mobilna | zmiana statusu (1); zgłoszenie potrzeby (3) | 1–3 |
| Mieszkaniec | mobilna | tylko czyta; telefon przenosi dane | 0 |

Każda informacja na ekranie ma wiek i źródło („12 min · mesh”). Interfejs jest ciemny, o wysokim kontraście, z jedną główną akcją na ekran.

## Co zobaczy jury

1. Telefony w trybie samolotowym. Placówka zgłasza potrzebę; na projektorze komunikat skacze między urządzeniami z licznikiem bajtów.
2. Sztab zatwierdza podpowiedź jednym kliknięciem.
3. Firma odrzuca ofertę; po kilku sekundach jest nowy przydział z wyjaśnieniem, a reszta planu stoi w miejscu.
4. Kierowca przyjmuje zadanie; dopiero wtedy zmienia się jego kolejka.
5. Zgłoszenie blokady mostu; telefon proponuje objazd.
6. Wstrzyknięta fałszywka zostaje odrzucona przez telefony.
7. Dostawa, potwierdzenie, nowy status na telefonie mieszkańca, prognoza wyczerpania magazynu.

## Jak to zbudujemy w 4 godziny

Kod piszą równolegle subagenci, orkiestrator pilnuje kontraktów i scala.

| Fala | Czas | Co powstaje | Ilu agentów naraz |
|---|---|---|---|
| 0 | 0:00 – 0:45 | Kontrakty (schemat, sygnatury, dane wzorcowe), trzy szkielety, kontenery, graf i kafle Warszawy | 1, potem 5 |
| 1 | 0:45 – 2:00 | 18 niezależnych modułów: rdzeń w Rust i Dart, planista, routing, transporty, ekrany i widoki na danych wzorcowych | do 12 |
| 2 | 1:50 – 3:00 | Składanie: orkiestracja serwera, symulator, silnik synchronizacji w aplikacji, panel na prawdziwym serwerze, testy end-to-end | 7 |
| 3 | 3:00 – 4:00 | Integracja na telefonach, poprawki, zamrożenie o 3:15, dwie próby demo | według potrzeb |

Dlaczego to się nie rozsypie przy scalaniu:

- **Kontrakty są zamrożone przed startem tłumu** i zmienia je tylko orkiestrator.
- **Każda paczka ma własne katalogi** i własną gałąź; nikt nie edytuje cudzych plików.
- **Ekrany powstają na danych wzorcowych**, a rdzeń jest sprawdzany wektorami, które Rust generuje, a Dart musi odtworzyć co do bajta.
- **Każda paczka ma swój potok:** implementacja → recenzja przez innego agenta → testy napisane po oddaniu przez jeszcze innego → poprawki → scalenie.
- **Symulator zastępuje telefony**, więc cała ścieżka jest testowana automatycznie, zanim ktokolwiek weźmie telefon do ręki.

## Plany B

| Ryzyko | Plan B | Decyzja |
|---|---|---|
| Nearby Connections zawodzi | Bezpośrednia synchronizacja telefonów w sieci lokalnej bez internetu (ten sam protokół) | T+2:30 |
| Kafle map nie działają w aplikacji | Mapa schematyczna rysowana z grafu ulic | w trakcie fali 1 |
| Awaria na scenie | Nagranie demo i przebieg na symulatorze | przed 11:00 |

## Czego świadomie nie robimy

- SMS i LoRa: atrapy i slajd.
- Szyfrowanie zleceń dla adresatów: zaprojektowane, nie zaimplementowane. Stany magazynów i oferty w ogóle nie opuszczają serwera.
- Moduł mObywatela: propozycja wdrożeniowa.
- Klucze w demo pochodzą z frazy scenariusza; rejestracja kodem QR jest poza zakresem.

## Twoje decyzje przed startem

1. Czy założenia ze [spec/README.md](spec/README.md) są trafne (zwłaszcza: co najmniej 3 telefony z Androidem, centrum Warszawy jako miasto demo)?
2. Rust na backendzie — tak?
3. Automatyczna ponowna oferta po odmowie, bez kliknięcia sztabu — tak?
4. Recenzja paczek krytycznych mocniejszym modelem niż Sonnet — tak?

Po akceptacji specyfikacji powstaje plan wykonawczy i startuje fala 0.

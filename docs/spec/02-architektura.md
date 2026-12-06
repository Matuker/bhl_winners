# 02 — Architektura

## 1. Komponenty

```mermaid
flowchart LR
  subgraph Teren["Teren — bez infrastruktury"]
    P["Placówka<br/>(Flutter)"]
    M["Mieszkaniec<br/>(Flutter, tylko odczyt)"]
    K["Kierowca<br/>(Flutter)"]
  end
  subgraph Sztab["Sztab — laptop albo Raspberry Pi, sieć lokalna"]
    S["sz-server<br/>(Rust, jeden plik)"]
    DB[("SQLite WAL<br/>dziennik zdarzeń")]
    PL["Planista ALNS"]
    RT["Routing<br/>graf OSM"]
    W["Panel web: trzy aplikacje<br/>sztab · spedycja · topologia"]
  end
  P <-- "mesh" --> M
  M <-- "mesh" --> K
  P <-. "mesh" .-> K
  K <-- "POST /v1/sync<br/>(brama)" --> S
  S --- DB
  S --- PL
  S --- RT
  W <-- "JSON + WebSocket" --> S
```

| Komponent | Odpowiedzialność | Nie robi |
|---|---|---|
| **Aplikacja mobilna** (jedna, cztery role nadawane przez sztab) | Lokalny dziennik zdarzeń, podpisywanie własnych zdarzeń, weryfikacja cudzych, synchronizacja meshem i z serwerem, projekcja widoków roli, trasy i objazdy z lokalnego grafu | Nie planuje przydziałów, nie zna stanów magazynów |
| **sz-server** | Jedyne źródło prawdy dla zleceń; dziennik; projekcja `World`; planista; cykl ofert i liczniki czasu; API panelu; punkt synchronizacji dla bram; podaje panel i dane map | Nie wymaga internetu ani żadnej usługi zewnętrznej |
| **Panel web** | Trzy osobne aplikacje: Sztab centralny, Spedycja, Topologia (na projektor); każda na własnym porcie, bez wspólnej nawigacji (rozdz. 08) | Nie trzyma kluczy, nie liczy niczego sam |
| **Symulator** (`sz-sim`) | Udaje telefony tym samym kodem rdzenia i tym samym protokołem; odtwarza scenariusz demo; wstrzykuje fałszywki | Nie jest częścią produkcyjną |

**Brama** to nie osobny komponent. Każdy telefon, który w danej chwili widzi adres serwera, wykonuje `POST /v1/sync` i przy okazji przenosi wszystko, co zebrał z meshu.

## 2. Jedna zasada, z której wynika reszta

Wszystko, co zmienia stan, jest **podpisanym zdarzeniem w dzienniku swojego autora**. Urządzenia wymieniają zdarzenia, których druga strona nie ma. Stan (mapa, kolejka, lista potrzeb) to wynik złożenia zdarzeń w ustalonym porządku.

Skutki:

- synchronizacja, historia i odtwarzanie po restarcie to ten sam mechanizm;
- duplikat dochodzący inną drogą jest rozpoznawany po `(autor, numer)` i ignorowany;
- przekaźnik nie musi być zaufany, bo odbiorca sprawdza podpis autora;
- mieszkaniec nie ma klucza, więc nie może niczego napisać. Liczba autorów jest mała, a skrót stanu ma kilkaset bajtów.

## 3. Przepływ danych: od potrzeby do dostawy

```mermaid
sequenceDiagram
  autonumber
  participant P as Placówka
  participant M as Mieszkaniec
  participant G as Kierowca-brama
  participant S as Serwer
  participant H as Sztab (panel)
  participant F as Spedytor (panel)
  participant K as Kierowca K3

  P->>P: NeedReported (podpis placówki)
  P-->>M: mesh: skrót stanu, potem brakujące zdarzenia
  M-->>G: mesh
  G->>S: POST /v1/sync
  S->>S: weryfikacja, zapis, planista (do 1,5 s)
  S-->>H: podpowiedź planu z wyjaśnieniem
  H->>S: Zatwierdź (1 kliknięcie)
  S->>S: OrderSet + OfferIssued, rezerwacja w magazynie
  S-->>F: oferta z licznikiem czasu
  F->>S: Odrzuć (albo brak odpowiedzi)
  S->>S: przeliczenie przyrostowe, nowa oferta do innej firmy
  F->>S: Akceptuj
  S->>S: Proposal(ADD) dla K3
  S-->>K: przy najbliższej synchronizacji
  K->>K: Przyjmij → ProposalAnswer, trasa z lokalnego grafu
  K-->>S: ProposalAnswer, OrderProgress (odebrano, dostarczono)
  P->>P: DeliveryConfirmed
  P-->>S: meshem albo przez bramę
  S->>S: zlecenie zamknięte, potrzeba zamknięta
```

Kierunek odwrotny (serwer → telefony) używa tego samego mechanizmu: zmiana statusu punktu albo nowe utrudnienie rozchodzi się meshem do wszystkich.

## 4. Warstwy wspólne dla serwera i aplikacji

Ta sama logika istnieje w dwóch językach. Zgodność pilnują wektory testowe (rozdz. 10).

| Warstwa | Rust | Dart | Opis w |
|---|---|---|---|
| Zdarzenia, podpisy, zegar, zaufanie, priorytety | `sz-core` | `mobile/lib/core/` | 03 |
| Zakresy „co mam”, magazyn zdarzeń, sesja synchronizacji | `sz-sync` | `mobile/lib/core/` | 03 |
| Projekcja stanu | `sz-domain` (pełna) | `mobile/lib/domain/` (widoki roli) | 03, 05, 07 |
| Routing po grafie | `sz-routing` | `mobile/lib/routing/` | 06 |
| Planista | `sz-planner` | — | 04 |

## 5. Struktura repozytorium

```
proto/sztafeta.proto            wspólny schemat (Rust i Dart)
data/
  scenario/warszawa.json        punkty, magazyny, firmy, pojazdy, stany, fraza demo
  graph/warszawa.szg            graf drogowy
  tiles/warszawa.pmtiles        kafle wektorowe
  map-assets/                   czcionki i ikony map (offline)
server/
  Cargo.toml                    workspace
  crates/core  sync  domain  routing  planner  server  sim  tools
mobile/                         aplikacja Flutter
  lib/core  domain  transport  routing  map  ui  features  app  contracts  gen
web/                            panel React
  src/api  store  ui  map  views/hq  views/dispatcher  views/topology  mocks
testdata/vectors/               wektory zgodności Rust ↔ Dart
tests/e2e/                      scenariusz end-to-end na symulatorze
scripts/                        uruchamianie demo, budowanie danych
docs/                           OVERVIEW.md, spec/, prezentacja/
docker/                         server.Dockerfile, dev.Dockerfile, proto.Dockerfile
docker-compose.yml  .dockerignore  .gitattributes  README.md
```

## 6. Model wdrożenia

- **Uruchamianie:** podstawowo w kontenerze (`docker compose up`); szczegóły i lista usług w rozdz. 12. Natywny plik wykonywalny daje to samo.
- **Demo:** laptop uruchamia `sz-server` (porty 8080, 8081, 8082) i przeglądarkę z trzema aplikacjami panelu (po jednej na port). Telefony znają adres serwera z ustawień aplikacji. Telefon „z internetem” to ten, który jest w sieci laptopa.
- **Docelowo:** ten sam plik na Raspberry Pi w sztabie, zasilanie z akumulatora, punkt dostępowy Wi-Fi. Przy działającym internecie serwer jest dodatkowo osiągalny z sieci komórkowej.
- **Restart serwera:** otwiera SQLite, odtwarza `World` z dziennika, wznawia liczniki ofert z czasów zapisanych w zdarzeniach.

## 7. Co jest poufne i gdzie żyje

| Dane | Gdzie są | Kto widzi |
|---|---|---|
| Stany magazynów | telefon magazyniera i serwer (zakres „bezpośredni”: nigdy przez mesh) | magazynier (własny magazyn), sztab |
| Oferty, dostępność floty | tylko dziennik serwera (zakres „serwer”) | sztab, spedytor. Uwaga: `GET /api/state` jest widokiem sztabu i zwraca pełny stan niezależnie od `X-Actor`; ograniczenia firmy dotyczą poleceń i `GET /api/stock/sources` (rozdz. 05, sekcje 3 i 8) |
| Zlecenia, propozycje, postęp | mesh (bez szyfrowania w MVP) | interfejs pokazuje je kierowcy i placówce; mieszkaniec ich nie widzi |
| Punkty pomocy, statusy, utrudnienia, komunikaty | mesh | wszyscy |

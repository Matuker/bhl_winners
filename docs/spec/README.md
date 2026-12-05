# SZTAFETA — specyfikacja systemu (do przeglądu)

Status: **wersja robocza do akceptacji**, 5.12.2026. Po akceptacji powstaje z niej plan wykonawczy dla agentów (fale i paczki pracy z rozdziału 09).

Źródła: `prompt-plan-implementacji.md`, `SZTAFETA — opis systemu.md`, `Zadanie-SW.pdf`. Zasady projektowe z opisu systemu są wiążące.

## Jak czytać

| Plik | Zawartość | Kto musi przeczytać |
|---|---|---|
| [01-decyzje-i-zakres.md](01-decyzje-i-zakres.md) | Decyzje architektoniczne, MoSCoW, odpowiedzi na otwarte pytania, ryzyka | wszyscy |
| [02-architektura.md](02-architektura.md) | Komponenty, przepływ danych, struktura repozytorium | wszyscy |
| [03-model-danych-i-protokol.md](03-model-danych-i-protokol.md) | Schemat zdarzeń, podpisy, zegar, uzgadnianie stanu, priorytety, konflikty | wszyscy implementatorzy |
| [04-planista.md](04-planista.md) | Model ALNS, funkcja celu, cykl ofert, rezerwacje, prognoza | planista, serwer |
| [05-serwer-api.md](05-serwer-api.md) | Endpointy, kształt stanu JSON, orkiestracja, kontrakty crate'ów Rust | serwer, panel web |
| [06-trasy-i-mapy.md](06-trasy-i-mapy.md) | Graf drogowy, utrudnienia i wiarygodność, objazdy, mapy offline | routing, mobile, web |
| [07-mobile.md](07-mobile.md) | Aplikacja Flutter: warstwy, kontrakty Dart, ekrany ról, energia | mobile |
| [08-panel-web.md](08-panel-web.md) | Panel sztabu, spedytora i widok topologii | web |
| [09-plan-implementacji.md](09-plan-implementacji.md) | Fale, paczki pracy, własność plików, bramki, harmonogram 4 h | orkiestrator, wszyscy |
| [10-testy.md](10-testy.md) | Testy po oddaniu, wektory zgodności, scenariusz E2E | testerzy, recenzenci |
| [11-demo-i-prezentacja.md](11-demo-i-prezentacja.md) | Scenariusz demo, konspekt prezentacji, plan README | zespół |
| [12-kontenery.md](12-kontenery.md) | Co jest w kontenerze, komendy, wyjątki, pułapki na Windows | orkiestrator, paczki S5 i X1 |

Przegląd dla człowieka w jednym pliku: [../OVERVIEW.md](../OVERVIEW.md).

## Założenia przyjęte zamiast pytań

Prompt każe przyjmować założenia. Te mają największy wpływ na plan — popraw, jeśli są błędne.

| # | Założenie | Skutek, jeśli jest inaczej |
|---|---|---|
| Z1 | Implementuje orkiestrator (Claude) z subagentami Sonnet, człowiek akceptuje bramki i testuje na telefonach | Plan z rozdz. 09 nie jest planem dla ludzi „godzina po godzinie” |
| Z2 | Do demo są **co najmniej 3 telefony z Androidem** (placówka, mieszkaniec, kierowca-brama) i laptop (serwer + panel + projektor) — **potwierdzone 5.12** | — |
| Z3 | Maszyna deweloperska: Windows 11, 16 wątków, Flutter 3.35.6, Rust 1.99, Node 22, Docker, Android SDK 35 + emulator; brak `protoc` w PATH; maszyna wirtualna Dockera: 16 CPU, ok. 8 GB RAM | Kod protobuf generuje kontener `proto`, wynik commitujemy. Równoległe kompilacje agentów biegną natywnie, kontenery na bramkach (rozdz. 12) |
| Z4 | Miasto demo: centrum Warszawy z mostami na Wiśle (bbox 52.185–52.275 N, 20.94–21.09 E) | Zmiana miasta = ponowne wygenerowanie grafu i kafli (ok. 10 min) |
| Z5 | Telefony demo pozwalają na tryb samolotowy z włączonym Bluetooth i lokalizacją (standard Androida) | Pytanie o wariant meshu (rozdz. 09, sekcja 9) |
| Z6 | Po 4 h budowy zostaje reszta nocy i poranek na telefony, dopracowanie, prezentację i nagranie | — |

## Świadome odstępstwa od promptu

1. **Panel web nie używa Protocol Buffers.** Jest cienkim klientem serwera sztabu (JSON + WebSocket w sieci lokalnej). Wspólny schemat binarny obowiązuje tam, gdzie liczy się transfer: Rust ↔ Dart. Oszczędza to trzecią implementację kodeka i podpisów.
2. **Klucze ról webowych (sztab, spedytorzy) trzyma serwer.** Panel działa na tym samym laptopie/LAN co serwer. Docelowo: klucze w przeglądarce (WebCrypto).
3. **Szyfrowanie dla adresatów jest poza MVP** (w prompcie opcjonalne). Dane wrażliwe ukrywamy na poziomie interfejsu, a stany magazynów i oferty w ogóle nie opuszczają serwera.
4. **Plan godzinowy dla osób zastąpiony planem fal dla agentów** (4 h), z osobnym szkicem reszty hackathonu.
5. **Testy powstają po oddaniu funkcji** (zgodnie z życzeniem), pisze je inny agent niż implementator. Wyjątek: wektory zgodności Rust ↔ Dart są częścią kontraktu.

## Decyzje do potwierdzenia przed startem

1. Rust na backendzie (uzasadnienie w 01, sekcja 1).
2. Nearby po Bluetooth jako transport pokazu; próba na Twoich telefonach w trybie samolotowym ok. T+0:50 (15 min). LAN powstaje równolegle do testów bez telefonów.
3. Automatyczne ponowne wysłanie oferty do kolejnego przewoźnika po odmowie, bez dodatkowego kliknięcia sztabu (01, pytanie 3).
4. Recenzja paczek krytycznych (rdzeń zdarzeń, synchronizacja, planista, orkiestracja) mocniejszym modelem niż Sonnet.

## Uwagi z przeglądu (5.12) i gdzie zostały naniesione

| Uwaga | Zmiana | Gdzie |
|---|---|---|
| Konteneryzować wszystko, co się da | Kontener jako podstawowy sposób uruchamiania, testów na bramkach i budowania; pętla agentów natywna (Docker ma ok. 8 GB RAM) | 12; 01 §1; 09 |
| Nie przechodzić na plan B automatycznie | Każde odejście od planu A to pytanie do człowieka z wariantami i kosztami; zakaz cichych zamienników u implementatorów | 09 §1, §4, §6, §9; 01 §4 |
| Rola jest nadawana, nie wybierana | Rola wyłącznie z `KeyGrant`; brak przełącznika ról; aktywacja demo do przygotowania telefonów; rejestracja urządzeń w panelu („powinno być”); docelowo dwie dystrybucje | 03 §3; 05 §9; 07 §6; 08 §3–4 |
| System, który zna stan magazynów | Ewidencja magazynów na serwerze: gdzie jest towar, „Zleć przewóz” do firm, przesunięcia między magazynami | 05 §8; 04 §8; 08 §3 |
| Wysoka kompresja | Skrót stanu 8 B, DEFLATE ze wspólnym słownikiem, wyjaśnienia jako kody, pomiar trzech liczb na żywo | 03 §5, §9; 10 |
| Pokaz z trybem samolotowym | Obowiązkowy element; Nearby po Bluetooth w zakresie „musi być”; próba na telefonach już w T+0:50 | 07 §8; 11 §2–3; 09 §6 |
| Atrakcyjnie, ale minimalistycznie i profesjonalnie | Kierunek wizualny, zaplanowane efektowne momenty, lista zakazów, wzornik do akceptacji przed ekranami | 07 §5; 08 §2; 09 §6 |

Moje interpretacje do potwierdzenia:

- „Rola rozdzielona” rozumiem jako: jeden klucz = jedna rola, a docelowo osobne dystrybucje aplikacji (publiczna i floty). W MVP zostaje jedna aplikacja.
- **Rozstrzygnięte 5.12:** stan magazynów prowadzi osobna rola magazyniera (03 §2, 05 §8, 07 §6); jedna aplikacja z rolą z nadania; kompresja w wariancie ze specyfikacji.
- Mocniejsza wersja kompresji — jeden podpis na ciąg zdarzeń autora — jest opisana jako kolejny krok, poza zakresem 4 h (03 §9).

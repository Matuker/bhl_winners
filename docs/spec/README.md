# ARKA — specyfikacja techniczna

Szczegółowy opis systemu dla osób, które chcą zrozumieć lub rozwijać kod. Przegląd całości: [../../DOKUMENTACJA.md](../../DOKUMENTACJA.md), skrót w jednym pliku: [../OVERVIEW.md](../OVERVIEW.md).

Źródła: [`docs/discussions/ARKA — opis systemu.md`](../discussions/ARKA%20—%20opis%20systemu.md) (zasady projektowe są wiążące) i `Zadanie-SW.pdf`.

## Rozdziały

| Plik | Zawartość |
|---|---|
| [01-decyzje-i-zakres.md](01-decyzje-i-zakres.md) | Decyzje architektoniczne, zakres MoSCoW, odpowiedzi na otwarte pytania |
| [02-architektura.md](02-architektura.md) | Komponenty, przepływ danych, struktura repozytorium |
| [03-model-danych-i-protokol.md](03-model-danych-i-protokol.md) | Schemat zdarzeń, podpisy, zegar, uzgadnianie stanu, priorytety, konflikty, kompresja |
| [04-planista.md](04-planista.md) | Model ALNS, funkcja celu, cykl ofert, rezerwacje, prognoza |
| [05-serwer-api.md](05-serwer-api.md) | Endpointy, kształt stanu JSON, orkiestracja zdarzeń, kontrakty crate'ów Rust, ewidencja magazynów, nadawanie ról |
| [06-trasy-i-mapy.md](06-trasy-i-mapy.md) | Graf drogowy, utrudnienia i wiarygodność, objazdy, mapy offline |
| [07-mobile.md](07-mobile.md) | Aplikacja Flutter: warstwy, kontrakty Dart, ekrany ról, energia, Nearby |
| [08-panel-web.md](08-panel-web.md) | Panel: Sztab centralny, Spedycja, Topologia |
| [10-testy.md](10-testy.md) | Co sprawdzają testy, wektory zgodności, scenariusz E2E, lista ręczna |
| [11-demo-i-prezentacja.md](11-demo-i-prezentacja.md) | Scenariusz demo i prezentacja |
| [12-kontenery.md](12-kontenery.md) | Co jest w kontenerze, komendy, wyjątki, pułapki na Windows |

## Świadome uproszczenia

1. **Panel web nie używa Protocol Buffers.** Jest cienkim klientem serwera sztabu (JSON + WebSocket w sieci lokalnej). Wspólny schemat binarny obowiązuje tam, gdzie liczy się transfer: Rust ↔ Dart.
2. **Klucze ról webowych (sztab, spedytorzy) trzyma serwer.** Panel działa na tym samym laptopie lub w tej samej sieci lokalnej co serwer. Docelowo: klucze w przeglądarce (WebCrypto).
3. **Szyfrowanie dla adresatów jest poza prototypem.** Dane wrażliwe ukrywamy na poziomie interfejsu, a stany magazynów i oferty w ogóle nie opuszczają serwera.

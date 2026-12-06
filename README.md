# ARKA

System koordynacji logistyki kryzysowej, który działa **bez internetu i bez sieci komórkowej**. Potrzeby placówek, zlecenia przewozu, blokady dróg i dostępność punktów pomocy wędrują jako podpisane komunikaty z telefonu na telefon przez Bluetooth (także między pojazdami floty), aż trafią do serwera sztabu działającego na laptopie w sieci lokalnej.

**Zespół Szyszki:** Mateusz Giermek, Natan Dworok, Przemysław Borczak, Mateusz Lerke
BEST Hacking League 2026, kategoria Software, temat „Cyfrowa Tarcza: Systemy Odporne na Kryzys”.

**Pełna dokumentacja: [DOKUMENTACJA.md](DOKUMENTACJA.md)** — zasada działania, budowa, mechanizmy, technologie, uruchomienie i testy.

## Najważniejsze

- **Offline-first i mesh:** aplikacje działają w pełni na danych lokalnych; telefony w trybie samolotowym wymieniają dane przez Nearby Connections (Android i iPhone); każdy telefon, który widzi serwer, staje się bramą.
- **Podpisane zdarzenia:** każda zmiana jest podpisana kluczem Ed25519 autora, więc fałszywki są odrzucane, a przekaźnik nie musi być zaufany. Role nadaje wyłącznie sztab.
- **Minimalny transfer:** zgłoszenie potrzeby to 103 B (JSON: 306 B), kontakt bez zmian ok. 118 B, najważniejsze komunikaty idą pierwsze, trasy liczy sam telefon.
- **Planista ALNS:** dobiera magazyn, firmę i pojazd, wyjaśnia decyzję jednym zdaniem i po odmowie firmy przelicza tylko to, co odpadło. Kolejka kierowcy zmienia się tylko po jego potwierdzeniu.
- **Moduł mObywatela:** mesh wymaga gęstej sieci telefonów, dlatego publiczną część systemu proponujemy jako moduł mObywatela — aplikacji, którą ma już znacząca część społeczeństwa (ok. 13,5 mln użytkowników w październiku 2026 według Ministerstwa Cyfryzacji) i która jest zaufanym źródłem informacji.
- **Pełna ścieżka:** zgłoszenie potrzeby → plan → oferta dla firmy → kierowca → objazd blokady → dostawa → potwierdzenie odbioru.

## Szybki start

Wymagany jest tylko Docker.

```sh
SZ_REAL_DRIVERS_ONLY=false docker compose --profile demo up   # serwer, panel i symulowane telefony
```

| Aplikacja | Adres |
|---|---|
| Sztab centralny | http://localhost:8080 |
| Spedycja | http://localhost:8081 |
| Topologia (na projektor) | http://localhost:8082 |

Sam serwer do pracy z prawdziwymi telefonami: `docker compose up`. APK na Androida: `docker compose --profile tools run --rm apk` (wynik w `dist/sztafeta.apk`). Szczegóły: [DOKUMENTACJA.md, sekcja 7](DOKUMENTACJA.md#7-uruchomienie).

## Technologie

Rust (axum, tokio, SQLite) · Flutter · Nearby Connections · Protocol Buffers · Ed25519 · React + TypeScript + Vite · MapLibre / PMTiles · OpenStreetMap · Docker Compose

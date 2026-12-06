# ARKA — aplikacja mobilna

Aplikacja Flutter systemu ARKA (Android, iOS, Windows) dla wszystkich ról mobilnych: kierowcy, placówki, magazyniera i mieszkańca. Rolę nadaje sztab; bez nadania telefon jest mieszkańcem. Opis całego systemu: [../DOKUMENTACJA.md](../DOKUMENTACJA.md), szczegóły aplikacji: [../docs/spec/07-mobile.md](../docs/spec/07-mobile.md).

W kodzie występuje robocza nazwa `sztafeta` (pakiet Dart, identyfikator aplikacji `pl.sztafeta.sztafeta`); na telefonie aplikacja nazywa się ARKA.

## Budowanie i testy (Flutter 3.35.6)

```sh
flutter pub get
flutter analyze && flutter test
flutter build apk --release          # Android
flutter run -d <urządzenie>          # iOS (Mac z Xcode, iOS ≥ 15) albo Windows
```

Bez lokalnego Fluttera: `docker compose --profile tools run --rm apk` (z katalogu głównego repozytorium) buduje `dist/sztafeta.apk`.

## Struktura `lib/`

| Katalog | Zawartość |
|---|---|
| `core/` | protokół: kodek, podpisy Ed25519, zegar HLC, zaufanie, priorytety, magazyn zdarzeń (SQLite), sesja synchronizacji, kompresja |
| `domain/` | projekcja zdarzeń na modele widoków, objazdy, prognozy |
| `contracts/` | interfejs między ekranami a resztą aplikacji |
| `transport/` | Nearby Connections, LAN (UDP + TCP), HTTP do serwera, harmonogram synchronizacji |
| `routing/` | graf drogowy i A* |
| `map/` | podkład mapy offline (PMTiles i mapa schematyczna) i warstwy |
| `features/` | ekrany ról: kierowca, placówka, magazynier, mieszkaniec, łączność |
| `ui/` | motyw i wspólne komponenty |
| `app/` | start, aktywacja urządzenia, silnik synchronizacji, praca w tle |
| `gen/` | kod wygenerowany z `proto/sztafeta.proto` |

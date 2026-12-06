# ARKA — przegląd w jednym dokumencie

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

**Uruchamianie w kontenerach.** `docker compose --profile demo up` stawia serwer, panel i symulowane telefony, więc całą ścieżkę widać w przeglądarce bez żadnego sprzętu. W kontenerach biegną też testy, generowanie kodu ze schematu, budowanie danych map i APK.

## Sześć pomysłów, na których stoi projekt

**1. Wszystko jest podpisanym zdarzeniem.** Każda zmiana (zgłoszenie potrzeby, status punktu, potwierdzenie kierowcy) to mały komunikat podpisany kluczem autora i dopisany do jego dziennika. Urządzenia wymieniają zdarzenia, których druga strona nie ma. Historia, synchronizacja i odtwarzanie po restarcie to jeden mechanizm. Fałszywka bez ważnego podpisu nie jest wyświetlana ani przekazywana dalej.

**2. Każdy bajt się liczy.** Przy kontakcie urządzenia wymieniają najpierw 8-bajtowy skrót stanu; jeśli jest równy, kończą po ok. 118 bajtach. W przeciwnym razie idą wyłącznie brakujące zdarzenia, najważniejsze najpierw, w paczkach kompresowanych ze wspólnym słownikiem. Zgłoszenie potrzeby waży 103 bajty. Trasy i zdania wyjaśnień nie są przesyłane wcale: telefon liczy je sam. Na ekranie widać trzy liczby: na łączu, przed kompresją i ile zająłby JSON.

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
  P->>T: „Woda, wystarczy na 2 h” (podpisane, 103 B)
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

## Czego świadomie nie robimy

- SMS i LoRa: kanały docelowe, niezaimplementowane.
- Szyfrowanie zleceń dla adresatów: zaprojektowane, nie zaimplementowane. Stany magazynów i oferty w ogóle nie opuszczają serwera.
- Moduł mObywatela i osobne dystrybucje aplikacji (publiczna, floty): propozycja wdrożeniowa.
- Jeden podpis na ciąg zdarzeń autora (mocniejsza oszczędność transferu): opisany jako kolejny krok.

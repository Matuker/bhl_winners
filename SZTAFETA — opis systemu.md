# SZTAFETA — opis systemu

System koordynacji logistyki kryzysowej · nazwa robocza

Dec 5, 2026 · @Someone

## Wizja i problem

SZTAFETA utrzymuje przepływ informacji między placówkami pomocy, sztabem kryzysowym, spedytorami i kierowcami także wtedy, gdy padnie internet i sieć komórkowa. Kierowca zawsze ma najświeższe dane, jakie da się do niego dostarczyć, a mieszkańcy widzą, gdzie i jaka pomoc jest dostępna.

**Problem.** Podczas blackoutu, powodzi czy awarii infrastruktury scentralizowane systemy przestają działać w pierwszych minutach. Kierowcy jadą według nieaktualnych informacji, sztab nie wie, czego brakuje w szpitalach, a mieszkańcy nie wiedzą, gdzie szukać pomocy. Brak informacji rodzi plotki i panikę.

**Teza.** Ciągłość łączności jest formą bezpieczeństwa publicznego. Gdy ludzie widzą, że pomoc istnieje i jest w drodze, rzadziej panikują, nie tłoczą się w niewłaściwych miejscach i nie wykupują zapasów.

**Dwie części jednego systemu.** Część logistyczna łączy sztab, spedytorów i kierowców. Część publiczna to mapa pomocy dla mieszkańców, z trybem dla placówek, które zgłaszają swoje potrzeby i dostępność.

## Zasady projektowe

Siedem zasad, z których wynika każda decyzja techniczna w systemie.

- **Offline-first.** Każda aplikacja działa w pełni na danych zapisanych lokalnie. Sieć przyspiesza synchronizację, ale nie jest warunkiem działania.
- **Kolejka kierowcy jest nienaruszalna bez jego potwierdzenia.** Gdy nie ma łączności z kierowcą, system nie zmienia jego kolejki. Każda zmiana jest propozycją, która obowiązuje dopiero po potwierdzeniu, a do tego czasu dyspozytor widzi status „oczekuje na potwierdzenie”.
  - Pilne zlecenie dla kierowcy bez łączności można zdublować u innego kierowcy. Pierwszy dostaje propozycję anulowania przy najbliższym kontakcie.
- **Świeżość zawsze widoczna.** Każda informacja ma znacznik wieku i źródła, np. „sprzed 12 min, przez mesh”. Użytkownik wie, na ile może jej ufać.
- **Wiele kanałów, automatyczne przełączanie.** Internet, SMS, mesh między telefonami, docelowo radio LoRa w pojazdach. Aplikacja sama wybiera najlepszy dostępny kanał.
- **Priorytety transmisji.** Gdy łącze jest słabe albo kontakt trwa kilka sekund, najpierw idą komunikaty krytyczne, a mapy na końcu.
- **Każdy komunikat podpisany.** Mesh przenosi dane przez cudze urządzenia, więc odbiorca sprawdza podpis autora, a nie ufa przekaźnikowi.
- **Publiczność tylko czyta.** Mieszkaniec nie może niczego zmienić, więc nikt nie „zatruje” mapy fałszywymi danymi. Zapisywać mogą tylko zweryfikowane konta.

## Role i uprawnienia

Pięć ról, od najszerszych do najwęższych uprawnień. Każda rola z prawem zapisu ma własny klucz kryptograficzny i podpisuje nim swoje komunikaty.

| Rola | Kto to jest | Widzi | Może | Aplikacja |
| --- | --- | --- | --- | --- |
| Sztab kryzysowy | Centrum zarządzania kryzysowego gminy, województwa lub rządu | Potrzeby placówek, magazyny, pulę kierowców, zlecenia w toku | Tworzy i priorytetyzuje zlecenia, przydziela kierowców z puli, publikuje komunikaty | Panel sztabu |
| Spedytor | Dyspozytor firmy transportowej albo floty służb | Swoją flotę i jej kolejki, utrudnienia, zlecenia od sztabu | Zgłasza wolnych kierowców do puli, zarządza kolejkami, pisze do kierowców i sztabu | Panel spedytora |
| Kierowca | Kierowca dostawczy albo ekipa techniczna | Swoją kolejkę, trasy, utrudnienia, mapę punktów | Potwierdza i realizuje zadania, zgłasza utrudnienia i dostawy, pisze do spedytora | Aplikacja kierowcy |
| Placówka | Szpital, punkt pomocy, schronienie (zweryfikowane konto) | Publiczną mapę, własne zgłoszenia i ich status | Aktualizuje swoją dostępność, zgłasza zapotrzebowanie | Aplikacja publiczna w trybie placówki |
| Mieszkaniec | Każdy, kto ma aplikację | Publiczną mapę z dostępnością punktów | Tylko czyta; jego telefon przekazuje dane dalej w meshu | Aplikacja publiczna |

## Komponenty systemu

System to cztery aplikacje, serwer centralny i warstwa łączności, którą tworzą same urządzenia w terenie.

&#91;embedded content: architektura systemu · trzy warstwy, mesh jako zapasowa łączność\]

Gdy kierowca albo placówka traci internet, ich dane idą meshem do najbliższej bramy. Serwer pozostaje jedynym źródłem prawdy dla zleceń, a mieszkańcy tylko czytają.

**Aplikacja kierowcy** (Android, telefon lub tablet w kabinie)

- Mapy offline obszaru działania i trasy do wszystkich zadań z kolejki, pobierane razem z zadaniami.
- Kolejka zadań: co, skąd, dokąd, priorytet, kontakt. Zmienia się tylko po potwierdzeniu przez kierowcę.
- Warstwa utrudnień na trasach (zalane ulice, nieprzejezdne mosty), każde z wiekiem informacji.
- Czat ze spedytorem, zgłaszanie utrudnień jednym dotknięciem, potwierdzenie dostawy.

**Panel spedytora** (aplikacja webowa z lokalną kopią danych)

- Flota na mapie: ostatnia znana pozycja, stan kolejki i czas od ostatniego kontaktu każdego kierowcy.
- Zgłaszanie wolnych kierowców do puli, z której korzysta sztab.
- Czat z kierowcami i sztabem.

**Panel sztabu**

- Obraz sytuacji: zapotrzebowania placówek, stany magazynów, pula kierowców, zlecenia w toku.
- Tworzenie zleceń, priorytety, przydział kierowców.
- Publikacja zmian dostępności punktów do aplikacji publicznej.

**Aplikacja publiczna** (tylko odczyt, docelowo moduł mObywatela)

- Mapa punktów pomocy, szpitali, schronień i punktów poboru wody, ze statusem dostępności i wiekiem informacji.
- Działa offline. Telefon automatycznie przekazuje aktualizacje dalej w meshu.

**Tryb placówki** (w aplikacji publicznej, po weryfikacji konta)

- Aktualizacja własnej dostępności, np. „otwarte”, „brak miejsc”, „brak wody”.
- Zgłaszanie zapotrzebowania (produkt, ilość, pilność) i śledzenie jego statusu.

**Serwer centralny i bramy**

- Serwer jest jedynym źródłem prawdy dla zleceń, przechowuje historię zdarzeń i rozsyła aktualizacje.
- Bramą staje się każde urządzenie, które akurat ma internet. Wysyła na serwer to, co zebrało z meshu, i pobiera nowe dane do rozesłania.

## Przepływ: od zgłoszenia potrzeby do dostawy

Zgłoszenie potrzeby dociera od placówki do kierowcy w siedmiu krokach i żaden z nich nie wymaga ciągłego internetu.

1. **Zgłoszenie.** Szpital w trybie placówki zgłasza zapotrzebowanie, np. wodę pitną o wysokiej pilności. Aplikacja podpisuje je kluczem placówki i nadaje mu unikalny identyfikator.
2. **Przekazanie meshem.** Zgłoszenie przechodzi z telefonu na telefon (mieszkańcy, pojazdy floty), aż trafi na urządzenie z internetem. Kopie, które dotrą różnymi drogami, łączą się po identyfikatorze.
3. **Brama.** Urządzenie z internetem przesyła zgłoszenie na serwer. Sztab widzi je na mapie potrzeb, z pilnością i czasem zgłoszenia.
4. **Zlecenie.** Sztab tworzy zlecenie: co, skąd (magazyn), dokąd, priorytet, termin. Przydziela je kierowcy z puli dostępnych, którą wcześniej zgłosili spedytorzy.
5. **Kolejka kierowcy.** Zlecenie trafia do spedytora i jako propozycja do kierowcy, razem z trasą, mapą offline i znanymi utrudnieniami. Do kolejki wchodzi dopiero po potwierdzeniu przez kierowcę.
6. **Dostawa.** Kierowca jedzie i po drodze zgłasza nowe utrudnienia. Placówka potwierdza odbiór w swojej aplikacji, a obie strony podpisują potwierdzenie.
7. **Domknięcie.** Potwierdzenie wraca do sztabu internetem albo meshem. Zgłoszenie się zamyka, a nowa dostępność placówki trafia do aplikacji publicznej.

Ten sam mechanizm działa w drugą stronę: zmiana statusu punktu pomocy rozchodzi się meshem do telefonów mieszkańców.

## Łączność i synchronizacja

Każde urządzenie trzyma lokalną kopię danych i przy każdym kontakcie wymienia zmiany najlepszym dostępnym kanałem.

**Kanały**, od najlepszego:

| Kanał | Do czego służy |
| --- | --- |
| Internet (komórkowy, satelitarny) | Pełna synchronizacja, pobieranie map |
| SMS | Krótkie komunikaty krytyczne, gdy dane mobilne nie działają |
| Mesh: Bluetooth LE, Wi-Fi Direct | Wymiana między telefonami w pobliżu, bez żadnej infrastruktury |
| LoRa w pojazdach (opcjonalnie) | Łączność na kilka kilometrów między pojazdami i bazą |

**Flota jako szkielet sieci.** Pojazdy jeżdżą między magazynami, placówkami i dzielnicami, więc fizycznie przewożą dane (zasada „przechowaj, przewieź, przekaż”). Kierowca, który mija punkt pomocy, przy okazji odbiera jego zgłoszenia i zostawia aktualizacje.

**Priorytety transmisji.** Przy krótkim kontakcie urządzenia najpierw wymieniają skrót swojego stanu (kilkaset bajtów), a potem brakujące zmiany w tej kolejności:

1. Potrzeby medyczne i zagrożenie życia, unieważnione klucze
2. Zmiany zleceń i potwierdzenia
3. Utrudnienia na trasach
4. Dostępność punktów pomocy
5. Wiadomości z czatu
6. Mapy

**Typy danych i konflikty.** Każdy komunikat ma identyfikator, autora, podpis, czas utworzenia, priorytet i czas ważności. Sposób łączenia zależy od typu danych:

| Dane | Autor | Rozwiązywanie konfliktów |
| --- | --- | --- |
| Zlecenia | Sztab | Wersjonowane; serwer jest źródłem prawdy |
| Kolejka kierowcy | Kierowca, po potwierdzeniu | Zmiana z zewnątrz to tylko propozycja do akceptacji |
| Zapotrzebowania | Placówka | Zdarzenia tylko dopisywane; duplikaty łączone po identyfikatorze |
| Dostępność punktu | Placówka, tylko dla siebie | Wygrywa najnowszy wpis autora; wiek informacji zawsze widoczny |
| Utrudnienia na trasach | Kierowcy, spedytorzy, sztab | Obserwacje z czasem; potwierdzenia zwiększają wiarygodność; wpis wygasa po czasie |
| Wiadomości | Uczestnicy rozmowy | Tylko dopisywane, z potwierdzeniem doręczenia |

## Bezpieczeństwo i zaufanie

Mesh przenosi dane przez telefony obcych ludzi, więc bezpieczeństwo opiera się na podpisach i szyfrowaniu, a nie na zaufaniu do przekaźników.

- **Klucze i weryfikacja.** Sztab weryfikuje placówki i spedytorów i wydaje im klucze, a spedytor wydaje klucze swoim kierowcom. Aplikacje mają klucze publiczne sztabu wgrane z góry, więc sprawdzają podpisy offline.
- **Odporność na fałszywki.** Komunikat bez ważnego podpisu nie jest wyświetlany ani przekazywany dalej. Fałszywe zgłoszenie potrzeby albo fałszywe zamknięcie drogi nie rozejdzie się po meshu.
- **Unieważnianie kluczy.** Lista unieważnionych kluczy, np. po kradzieży telefonu kierowcy, ma w meshu najwyższy priorytet.
- **Szyfrowanie.** Zlecenia, trasy i czat są zaszyfrowane dla adresatów. Telefony mieszkańców je przenoszą, ale nie mogą ich odczytać.
- **Co nie jest publiczne.** Mapa publiczna pokazuje punkty pomocy i ich dostępność. Nie pokazuje magazynów, stanów zapasów ani tras transportów, bo ułatwiłoby to kradzieże i napady.

## Dystrybucja i mObywatel

Mesh działa tylko wtedy, gdy aplikację ma wystarczająco dużo osób w okolicy. Dlatego aplikacja publiczna powinna docelowo być modułem mObywatela.

- **Zasięg od pierwszego dnia.** Według Ministerstwa Cyfryzacji mObywatel miał w październiku 2026 roku około 13,5 mln użytkowników ([źródło](https://www.tabletowo.pl/mobywatel-nowe-funkcje-zapowiedz-10-2026/)). Moduł w tej aplikacji rozwiązuje problem pustej sieci, bo nie trzeba namawiać ludzi do instalowania czegoś nowego.
- **Zaufanie.** Komunikat w aplikacji państwowej jest bardziej wiarygodny niż w nieznanej aplikacji, co ogranicza plotki.
- **Gotowość przed kryzysem.** Przy ostrzeżeniu RCB albo ogłoszeniu sytuacji kryzysowej moduł pobiera świeżą paczkę danych dla regionu i włącza przekazywanie w meshu.
- **Prywatność i bateria.** Udział w meshu nie ujawnia tożsamości ani lokalizacji użytkownika. Telefon przekazuje tylko podpisane komunikaty systemu i synchronizuje się w krótkich oknach, żeby oszczędzać baterię.

Do czasu integracji aplikacja publiczna działa jako osobna aplikacja. Integracja z mObywatelem to propozycja dla Ministerstwa Cyfryzacji, a nie warunek działania systemu.

## Zakres MVP na hackathon

Na hackathon budujemy całą ścieżkę z sekcji Przepływ na kilku telefonach i jednym laptopie. Integracje zewnętrzne zastępujemy atrapami.

| Element | W MVP | Później |
| --- | --- | --- |
| Aplikacja kierowcy | Kolejka, mapa offline regionu, potwierdzanie zmian, zgłaszanie utrudnień | Nawigacja zakręt po zakręcie, podpis odbiorcy |
| Panel spedytora i sztabu | Jedna aplikacja webowa z dwiema rolami | Osobne wdrożenia, szczegółowe uprawnienia |
| Aplikacja publiczna i tryb placówki | Mapa, statusy z wiekiem informacji, zgłaszanie potrzeby | Moduł w mObywatelu |
| Mesh | Wymiana między telefonami przez Bluetooth LE albo Wi-Fi Direct | LoRa w pojazdach |
| Serwer i bramy | Synchronizacja, podpisy, łączenie duplikatów | Wysoka dostępność, wiele regionów |

**Scenariusz demo**

1. Wszystkie urządzenia są online, sztab widzi mapę potrzeb i flotę.
2. Odcinamy internet: telefony przechodzą w tryb samolotowy z włączonym Bluetooth.
3. Placówka zgłasza potrzebę. Zgłoszenie przechodzi meshem przez telefon „mieszkańca” do jedynego telefonu z internetem.
4. Sztab tworzy zlecenie i przydziela je kierowcy, który jest offline. Panel pokazuje „oczekuje na potwierdzenie”, a kolejka kierowcy się nie zmienia.
5. Kierowca wchodzi w zasięg, pobiera zadanie razem z mapą i trasami, potwierdza je.
6. Kierowca dowozi towar, placówka potwierdza odbiór, a nowy status punktu pojawia się na telefonach „mieszkańców” przez mesh.

## Otwarte pytania

Decyzje, które zespół musi podjąć przed rozpoczęciem kodowania.

- [ ] Czy sztab przydziela konkretnego kierowcę, czy zlecenie trafia do spedytora, który sam wybiera kierowcę?
- [ ] Czy kierowca może odrzucić zadanie i co się wtedy dzieje?
- [ ] Po jakim czasie bez kontaktu sztab może zdublować pilne zlecenie u innego kierowcy?
- [ ] Jak placówki i spedytorzy dostają klucze przed kryzysem (rejestracja, weryfikacja)?
- [ ] Jaki obszar map offline kierowca pobiera domyślnie: cały region czy korytarze tras?
- [ ] Kto aktualizuje dostępność punktów bez własnego konta, np. gminnego punktu poboru wody?
- [ ] Jak bardzo mesh może obciążać baterię telefonów mieszkańców?
- [ ] Ostateczna nazwa projektu (SZTAFETA to nazwa robocza).

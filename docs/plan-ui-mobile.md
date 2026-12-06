# Plan dopracowania wyglądu aplikacji mobilnej SZTAFETA

Stan na **6.12.2026, ok. 02:50**. Sesja kończy się planem; kodu produkcyjnego nie zmieniano. Zrzuty „przed” i narzędzia do zrzutów leżą w [`docs/plan-ui-mobile/`](plan-ui-mobile/).

## 0. Założenia

| # | Założenie |
|---|---|
| Z1 | Wykonawcy: orkiestrator (sesja Claude) i do 4 subagentów Sonnet naraz. Pole „[UZUPEŁNIJ]” z promptu nie było wypełnione (pytanie P1). |
| Z2 | Wszyscy pracują w **jednym drzewie roboczym na rozłącznych plikach**, bez worktree, bo git prowadzi właściciel. Po każdym pakiecie orkiestrator podaje ścieżki do `git add`, a właściciel commituje. |
| Z3 | Gałąź: `ui-mobile` od `ios-nearby`, czyli od `master` z dodanym commitem iOS. Dzięki temu zmiany ikon i ekranu startowego od razu obejmują projekt iOS. Właściciel uruchamia: `git switch -c ui-mobile ios-nearby`. |
| Z4 | Demo na scenie idzie na prawdziwym stosie: trasy liczy graf drogowy. Dane wzorcowe (`MOCK=true`) mają trasy z 5 punktów w linii prostej, więc nadają się do oglądania ekranów, ale nie do zrzutów mapy na slajdy (pytanie P2). |
| Z5 | Ikony zostają przy Material Icons w wariancie outlined z SDK Fluttera: działają offline i nie wymagają nowego pakietu. Spec mówi o Material Symbols, ale ich czcionki nie ma w repo. Ujednolicamy tylko rozmiary: 20, 24, 28. |
| Z6 | Nie dodajemy pakietów. Ikonę aplikacji rysujemy wektorem Androida (adaptive icon), a PNG renderujemy testem Fluttera i skalujemy narzędziem `sips`. Bez `flutter_launcher_icons`. |
| Z7 | Zakres to warstwa prezentacji z promptu §6 plus zasoby natywne ikony i ekranu startowego (`android/app/src/main/res/`, `ios/Runner/Assets.xcassets/`, `LaunchScreen.storyboard`). |
| Z8 | Testów nie dopisujemy, bo zmiany dotyczą tylko UI. Istniejące testy aktualizujemy bez zmiany ich sensu. Punkt odniesienia z promptu i `STAN-PRAC.md`: 624 zielone, 8 pominiętych, 1 czerwony świadomie. **W tej sesji nie uruchamiałem pełnego `flutter test`.** Uruchomiłem tylko narzędzia zrzutów. |

## 1. Diagnoza stanu wyjściowego

**Źródło zrzutów.** Ekrany wyrenderowano bezgłowo testem Fluttera ([`narzedzia/zrzuty_ekranow_test.dart`](plan-ui-mobile/narzedzia/zrzuty_ekranow_test.dart)) na danych wzorcowych, w rozmiarze 411×891 dp, z czcionką Inter i ikonami. Mapę w tym samym kadrze wyrenderowało narzędzie [`narzedzia/zrzuty_mapy_test.dart`](plan-ui-mobile/narzedzia/zrzuty_mapy_test.dart). Próba na emulatorze jest opisana w §3.6. Telefonów demo nie było podłączonych.

| Zrzut | Co widać |
|---|---|
| [kolejka kierowcy](plan-ui-mobile/przed_driver_1_kolejka.png) | Dwa banery decyzji mają ten sam ciężar wizualny, a „Przyjmij” wygląda prawie jak „Odrzuć” (różni je tylko ramka akcentu). Uzasadnienie przydziału (`why`, kluczowe dla kryterium innowacyjności) ginie w szarym tekście. Karta bieżącego zadania jest poza ekranem. Dok z dwoma przyciskami po 64 dp zajmuje 170 dp. |
| [kolejka, przewinięta](plan-ui-mobile/przed_driver_2_kolejka_przewiniete.png) | Karta bieżącego zadania jest poprawna. Nagłówek „Następne” ma podwójne wcięcie (32 dp zamiast 16), bo `SectionHeader` dodaje własny padding. |
| [mapa kierowcy](plan-ui-mobile/przed_driver_3_mapa.png) | Mapa ma tylko 220 dp i siedzi w karcie wewnątrz listy. Etykieta wieku nachodzi na trasę. Lista utrudnień zabiera resztę ekranu. Baner objazdu jest poprawny, ale nie dominuje. |
| [zgłoś potrzebę](plan-ui-mobile/przed_facility_4_zglos_gotowe.png) | Zaznaczenie „2 h” sygnalizuje tylko kolor tekstu, a ramka 2 px jest ledwo widoczna. Wyłączony „Wyślij” to szara plama z przezroczystością 40%. Podsumowanie pilności jest poza ekranem: nie widać, co zostanie wysłane. Kafle produktów tworzą siatkę identycznych pudełek. |
| [„Zapisane.”](plan-ui-mobile/przed_facility_5_zapisane.png) | Ekran jest statyczny i nie mówi, co zapisano (produkt, ilość, „na ile wystarczy”). |
| [mapa mieszkańca](plan-ui-mobile/przed_resident_1_mapa.png) | Mapa w ramce, a nad nią tytuł, przełącznik i filtry zajmują ok. 200 dp. Filtry są ucięte. Znaczniki i etykiety wieku nakładają się, a etykiety nie mają podkładu. |
| [placówka, start](plan-ui-mobile/przed_facility_1_home.png) | Dobra baza. Nagłówek roli zawija się do 2 linii. Przełączniki to domyślny Material. |
| [pasek: tryb samolotowy](plan-ui-mobile/przed_common_6_pasek_samolot.png) | Kluczowy moment pokazu (krok 2) niczym się nie wyróżnia: szara ikona, a tekst zawija się przy „W pobliżu: 2”. |
| [uprawnienia](plan-ui-mobile/przed_common_3_uprawnienia.png) | Ekran poza tokenami: niebieski przycisk w kształcie pastylki (wbrew zasadzie „główny przycisk jasny”) i grubość 800, której Inter w repo nie ma (system ją syntetyzuje). |
| [mapa: schematyczna](plan-ui-mobile/mapa_A_schematic.png), [schematyczna, z15](plan-ui-mobile/mapa_F_schematic_z15.png) | Same linie dróg, bez Wisły, zieleni i nazw. Na zoomie 15 przy moście widać pustą czerń. Żółte podkreślenia etykiet na zrzucie A to artefakt renderu bez przodka `Material`; w aplikacji ich nie ma. |

**Problemy przekrojowe**

1. **Ramy aplikacji zjadają ekran.** Pasek łączności (2 linie, ok. 55 dp), nagłówek roli (ok. 72 dp), dolna nawigacja (72 dp) i dok akcji kierowcy (ok. 170 dp) zajmują ok. 370 z 891 dp. Na treść kolejki zostaje ok. 520 dp.
2. **Wszystko w ramkach.** Każda karta, baner, komunikat i chip ma obramowanie 1 px. Nie ma poziomów powierzchni, więc nic nie dominuje.
3. **Mapy w kartach.** Oba ekrany z mapą traktują ją jak element listy.
4. **Brak komunikatu o odrzuconej fałszywce** (spec 07 §6, scenariusz kroku 8: „Odrzucono 1 komunikat: nieważny podpis”). W kodzie go nie ma: odrzucenia widać tylko jako liczniki na ekranach „Łączność” i „Mój telefon”.
5. **Ruch:** pełnoekranowe potwierdzenie ma w kodzie komentarz „bez animacji”, choć tabela ruchu w spec 07 §5 je wymienia. Objazd zmienia się skokowo.
6. **Niespójności:** magiczne liczby (`SzSpace.s4 + 2`, szerokość 120, wysokość 72, znacznik 44, mapa 220, `fontSize: 18`, `48`). Funkcja pomocnicza w `build` (`seg()` w `resident_home.dart`). Domyślny `AppBar` na ekranach wewnętrznych.
7. **Ładowanie bez treści:** mapa mieszkańca w trakcie ładowania pokazuje `SizedBox.shrink()`. Podkład wektorowy podczas kopiowania pliku daje puste tło.
8. **Ikona aplikacji i ekran startowy:** ikona jest [domyślnym logo Fluttera](../mobile/android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png). Ekran startowy Androida w trybie jasnym jest biały (`launch_background.xml`), a iOS `LaunchScreen.storyboard` ma białe tło.
9. **Tekst techniczny:** nie znalazłem identyfikatorów hex w interfejsie (`World.labelOf` podstawia nazwę albo „Sztab”), a kody przyczyn odrzucenia mają polskie etykiety. Ten punkt jest w porządku.

## 2. Kierunek wizualny

Kierunek ze spec 07 §5 zostaje: kokpit lub dyspozytornia. Zmieniamy trzy rzeczy. Poziomy powierzchni robimy **odcieniem zamiast ramek**. **Jeden element dominuje** na ekranie: decyzja albo liczba kluczowa. **Mapa zajmuje całą powierzchnię**, a sterowanie leży na nieprzezroczystych płytkach nad nią.

### 2.1 Tokeny (zmiany i nowe)

```dart
abstract final class SzColors {
  // bez zmian: background 0B0D10, surface 161A1F, border 262C34, text F5F7FA, textSecondary A8B0BA,
  // accent 4DA3FF, critical FF5A4F, warning FFB020, positive 3DDC84, primaryButton F2F4F7
  static const Color surfaceRaised = Color(0xFF1D2229); // = panel --color-surface-2
  static const Color borderStrong = Color(0xFF3A434E);  // przyciski drugorzędne, pola
  static const Color textDim = Color(0xFF848D99);       // było 7B8490
  static const Color accentSubtle = Color(0xFF1E2D3E);  // tło zaznaczenia (akcent 14% na surface)
  static const Color scrim = Color(0xE00B0D10);         // płytki etykiet na mapie (88%)
}

abstract final class SzMapColors {
  static const Color earth = Color(0xFF12161B);       // = panel
  static const Color water = Color(0xFF16304A);
  static const Color green = Color(0xFF13201B);       // parki, lasy
  static const Color building = Color(0xFF181D23);    // od z14
  static const Color roadMinor = Color(0xFF262C34);
  static const Color roadMajor = Color(0xFF3A434E);
  static const Color roadHighway = Color(0xFF4C5765);
  static const Color bridge = Color(0xFF8D99A8);      // obrys 0B0D10, szerokość ×1,5
  static const Color labelStreet = Color(0xFFA8B0BA);
  static const Color labelPlace = Color(0xFFC7CDD4);
  static const Color labelWater = Color(0xFF7FAAD3);
  static const Color labelHalo = Color(0xFF0B0D10);   // obwódka 1,5 px
}

abstract final class SzMotion {
  static const Duration fast = Duration(milliseconds: 150);    // zaznaczenie, stan przycisku
  static const Duration normal = Duration(milliseconds: 200);  // zmiana stanu znacznika, kolor odliczania
  static const Duration slow = Duration(milliseconds: 250);    // potwierdzenie, gaśnięcie trasy, przestawienie listy
  static const Duration routeDraw = Duration(milliseconds: 700); // rysowanie objazdu (decyzja D5)
  static const Duration highlight = Duration(seconds: 2);      // podświetlenie zmiany (jak w panelu)
  static const Curve enter = Curves.easeOutCubic;
  static const Curve exit = Curves.easeInCubic;                // bez odbić i pętli
}

// SzSize: navBar 64 (było 72 w motywie), marker 40 (cel dotyku nadal 56), iconSmall 20, iconLarge 28.
// SzText: display 36 → 40; nowe numberLarge 36/w700 (główne odliczanie, podsumowanie trasy),
//         labelStrong 14/w600 (słowo stanu), sectionLabel 14/w600, wersaliki, odstęp 0,6, textSecondary.
```

**Kontrasty sprawdzone wzorem WCAG**

| Para | Kontrast | Wymóg |
|---|---|---|
| text na surfaceRaised | 14,9:1 | ≥ 7 |
| textSecondary na surfaceRaised | 7,3:1 | ≥ 7 |
| textDim (nowy) na bg / surface / raised | 5,8 / 5,2 / 4,8 | ≥ 4,5 (stary: 4,22 na raised) |
| accent na accentSubtle; text na accentSubtle | 5,3 i 13,0 | ≥ 4,5 i ≥ 7 |
| etykieta ulicy na earth | 8,3:1 | ≥ 4,5 |
| etykieta wody na water | 5,5:1 | ≥ 4,5 |
| most na wodzie | 4,7:1 | widoczność |
| trasa / objazd / blokada na earth | 16,5 / 6,9 / 5,9 | widoczność |
| woda na earth: nowa / panelowa `#0E1A26` | 1,35 / **1,03** | panelowa jest praktycznie niewidoczna |

### 2.2 Komponenty

| Komponent | Zmiana | Sygnatura (nowe parametry) |
|---|---|---|
| `Surface` | domyślnie bez ramki; poziom odcieniem; ramka tylko na życzenie (element interaktywny lub zaznaczony) | `Surface({required Widget child, EdgeInsetsGeometry padding, SurfaceTone tone = SurfaceTone.base, Color? borderColor})`, `enum SurfaceTone { base, raised }` |
| `DecisionBanner`, `ChoiceRow`, `ChoiceButton`, `StateNotice` | przeniesione z `driver_widgets.dart` do `lib/ui/decision_banner.dart` (nazwy typów bez zmian, testy szukają `ChoiceButton`). Baner: tło raised, ramka akcentu, tytuł 20/w600, osobna linia „Dlaczego: …” z ikoną `info_outline`. Pozytywny wybór to jasny przycisk główny 64 dp, negatywny to drugorzędny z ramką `borderStrong` | `DecisionBanner({…, String? why})` |
| `BigActionButton` | stan wyłączony: tło surface, tekst textDim, ramka border zamiast przezroczystości 40% | bez zmian |
| `ConnectivityBar` | jedna linia 56 dp; `Text.rich` z pogrubionymi wartościami i cyframi tabelarycznymi; ikona stanu (samolot, chmura) na kwadracie 32 dp w kolorze raised; zmiana „W pobliżu” podświetla liczbę akcentem przez `SzMotion.normal`. Teksty ze spec bez zmian (testy szukają „Serwer:”) | bez zmian |
| `RoleHeader` | dwie linie: nazwa (16/w600), a pod nią „rola nadana przez sztab · SpedPol” (14). Dla mieszkańca jedna linia „Mieszkaniec · bez nadanej roli” | bez zmian |
| `SzBottomNav` (nowy, w miejsce `NavigationBar`) | 64 dp; pasek akcentu 2 dp nad wybraną pozycją; etykieta 14/w600 | `SzBottomNav({required List<SzNavItem> items, required int selectedIndex, required ValueChanged<int> onSelected})` |
| `SectionHeader` | bez własnego poziomego paddingu (decyduje rodzic); styl `sectionLabel` | bez zmian |
| `AgeTag` | wariant na mapę na płytce `scrim` | `AgeTag({…, bool onMap = false})` |
| `FullScreenConfirmation` | wejście: zanikanie 0→1 i skala ikony 0,9→1 w `SzMotion.slow`, bez odbicia; linie faktów pod tytułem | `FullScreenConfirmation({…, List<String> facts = const []})` |
| `Countdown` | przejście koloru przy progach (`AnimatedDefaultTextStyle`, `SzMotion.normal`); opcja `numberLarge` | bez zmian |
| `ProductTile`, wybór „Na ile wystarczy” | zaznaczenie: tło accentSubtle, ramka akcentu 2 dp, znacznik `check` | bez zmian |
| `UrgencyTag`, `AvailabilityChip` | bez ramki: ikona i słowo (`labelStrong`) w kolorze stanu | bez zmian |
| `MapPlate` (nowy) | nieprzezroczysta płytka raised z ramką 1 px nad mapą, bez szkła i rozmycia | `MapPlate({required Widget child, EdgeInsetsGeometry padding})` |
| `RejectionNotice` (nowy) | baner pod paskiem łączności przez 4 s: ikona `gpp_bad_outlined` w kolorze critical, „Odrzucono 1 komunikat: nieważny podpis” | `RejectionNotice({required int count, required String reason})` |

### 2.3 Odstępstwa od spec 07 §5 do decyzji właściciela

| # | Odstępstwo | Dlaczego (kryterium) | Rekomendacja |
|---|---|---|---|
| D1 | Domyślny podkład mapy: **wektorowy ze stylem SZTAFETY**. Schematyczny zostaje jako zaślepka ładowania i tryb oszczędny | Design 20%: mapa przestaje wyglądać sztucznie, a Wisła i mosty niosą scenariusz demo | tak, warunkowo po bramce G1 na SM-G990B |
| D2 | Karty informacyjne bez ramki 1 px; poziom powierzchni odcieniem (`surfaceRaised`); ramka tylko przy elementach interaktywnych i zaznaczonych | jasna hierarchia, mniej „wszystko w ramkach” | tak |
| D3 | `textDim` z `#7B8490` na `#848D99` | kontrast ≥ 4,5 na nowej powierzchni (było 4,22) | tak; w panelu tylko jeśli używa tego odcienia |
| D4 | Paleta mapy: woda `#16304A`, zieleń `#13201B`. Panel ma `#0E1A26` i `#141A1A` (woda 1,03:1, niewidoczna) | czytelna Wisła; spójność zrzutów panelu i telefonu | tak, w obu aplikacjach (pytanie P3) |
| D5 | Rysowanie objazdu trwa **700 ms** zamiast 150–250 ms | 250 ms nie da się zobaczyć na projektorze; to jest moment „objazd” z tabeli ruchu | tak, jako jedyny wyjątek |
| D6 | Nowy odcień tła zaznaczenia `accentSubtle` | akcent oznacza „element aktywny”; samą ramką zaznaczenie jest nieczytelne | tak |
| D7 | Zmiana stanu punktu na mapie: przejście 200 ms plus jednorazowy pierścień akcentu przez 2 s (bez pętli) | krok 9 demo: jury ma zauważyć zmianę na telefonie mieszkańca | tak |
| D8 | Pozytywny wybór w banerze („Przyjmij”, „Jadę objazdem”) staje się jasnym przyciskiem głównym. Dopóki czeka decyzja, przycisk etapu w doku („Odebrano”) jest drugorzędny | zasada „jedna główna akcja na ekran”; teksty i liczba dotknięć bez zmian | tak |
| D9 | Nagłówki sekcji 14/w600 wersalikami zamiast tytułu 20 sp | treść dominuje nad etykietą sekcji | tak |
| D10 | Etykiety mapy 13–14 sp (ulice 13, główne ulice, dzielnice i woda 14) | gęstość etykiet na mapie przy czytelnym kontraście | tak |
| D11 | Znacznik punktu: rodzaj pokazuje ikona, a stan pierścień w kolorze stanu z glifem o innym kształcie dla każdego stanu. Słowo stanu pojawia się na karcie po dotknięciu i w etykiecie od zoomu 15. Wiek zostaje zawsze widoczny (`AgeTag` na płytce) | słowo przy każdym znaczniku na przeglądzie miasta to tłok; kolor nadal nie jest jedynym nośnikiem (glif) | tak |
| D12 | Mapa kierowcy na całą wysokość; lista utrudnień przenosi się do arkusza otwieranego płytką „Utrudnienia: 2” | mapa jest treścią tego ekranu; liczba dotknięć akcji ze spec 07 §6 bez zmian (przegląd listy +1) | tak |
| D13 | Nowy baner o odrzuconej fałszywce (brak w kodzie, jest w spec) | krok 8 demo: bez tego telefon nic nie pokazuje | tak |
| D14 | Własna ikona aplikacji: trzy węzły połączone łamaną (przekazywanie komunikatu), ostatni w kolorze akcentu, na tle `#0B0D10`; ekran startowy `#0B0D10` | pierwszy kontakt na scenie i na zrzutach | tak |

## 3. Mapa

### 3.1 Próba podkładów (wynik)

| Wariant (ten sam kadr) | Zrzut | Ocena |
|---|---|---|
| Schematyczny, warstwy demo | [A](plan-ui-mobile/mapa_A_schematic.png) | Siatka linii bez kontekstu. Nie widać rzeki ani mostu, więc blokada mostu nic nie mówi. |
| Schematyczny, z15 przy moście | [F](plan-ui-mobile/mapa_F_schematic_z15.png) | Pusta czerń w miejscu Wisły. |
| Wektorowy `darkV4` bez zmian, z15 | [C](plan-ui-mobile/mapa_C_vector_darkV4_z15.png) | Rzeka i zabudowa są, ale w neutralnej szarości niezgodnej z tokenami, a woda jest jaśniejsza od lądu. Etykiet nie ma ani w teście, ani na emulatorze (przyczyna w opisie poniżej). |
| **Wektorowy, szkic stylu SZTAFETY**, z13 | [D](plan-ui-mobile/mapa_D_style_sztafeta_z13.png) | Wisła czytelna, polskie nazwy ulic w Inter, mosty jaśniejsze, blokada mostu Śląsko-Dąbrowskiego na czerwono, objazd w akcencie wzdłuż ulic. **To jest kierunek.** |

Plik kafli: Protomaps v4, zoom 0–14, 96 kafli, bbox 20,94–21,09 E × 52,185–52,275 N, 7,7 MB. Warstwy mają pole `name:pl` i flagę `is_bridge`. Rysunek etykiet bierze rodzinę czcionki z `text-font[0]`, więc `["Inter"]` daje wbudowany Inter.

**Na emulatorze** (szczegóły w §3.6): kafle są narysowane po 2 s od zimnego startu w trybie samolotowym; po przybliżeniu gotowe po 0,4 s; logcat bez błędów sieci. `darkV4` bez zmian nie rysuje żadnych etykiet. Najpewniej czytnik stylu nie obsługuje jego złożonych wyrażeń `text-field`: brakująca czcionka „Noto Sans” dałaby etykiety czcionką zastępczą, a nie ich brak. Szkic stylu z prostym `coalesce` i `Inter` je rysuje, więc własny styl jest konieczny, a nie tylko ładniejszy.

**Rekomendacja:** podkład wektorowy ze stylem SZTAFETY jako domyślny (D1) pod warunkiem przejścia bramki G1 na SM-G990B: płynne przesuwanie, a pierwszy kadr widoczny w czasie poniżej 2 s po wejściu na mapę.

### 3.2 Styl

- **Plik:** nowy `lib/map/map_style.dart`. Funkcja `List<Map<String, Object>> sztafetaMapLayers()` zwraca ok. 25 warstw przepisanych z filtrów Protomaps v4 (licencja CC0). Budowa przez `ProtomapsThemes(glyphs: '', sources: {'protomaps': {'type': 'vector'}}).build(...)`. Test `m6_spec_warstwy` sprawdza, czy w `lib/map` nie ma `http`, a domyślne wartości `ProtomapsThemes` zawierają adresy, więc nie mogą trafić do naszego pliku.
- **Uwaga:** szkic w narzędziu łata `themeDark` z `src/` pakietu (import implementacyjny). Do kodu produkcyjnego to się nie nadaje: to obejście, a nie rozwiązanie. Właściwa droga to własna, krótka lista warstw.
- **Kolory:** `SzMapColors` (§2.1). Kolor tła stylu to `background` = `#0B0D10`.
- **Mosty:** warstwy `roads_bridges_*` w kolorze `bridge`, szerokość ×1,5, obrys `#0B0D10`. Mosty nad Wisłą widać z daleka.
- **Etykiety:** `text-font: ["Inter"]`, `text-field: ["coalesce", ["get","name:pl"], ["get","name"]]`, obwódka `labelHalo` 1,5.
- **Gęstość etykiet według zoomu:** dzielnice od z11, Wisła od z12, główne ulice od z13, pozostałe od z15. Bez warstwy POI (brak ikon offline), lotniska i kolei pod etykietami. Zabudowa od z14.
- **Wydajność:** zostaje tryb `VectorTileLayerMode.raster` (domyślny, najlepszy klatkaż). `fileCacheTtl` zmieniamy z `Duration.zero` na 30 dni: wyrenderowane kafle trafiają do pamięci podręcznej na dysku, więc drugie wejście jest natychmiastowe. Rozgrzewka: przed pokazem raz otworzyć mapę na każdym telefonie.
- **Ładowanie:** dopóki dostawca kafli się nie otworzy (pierwsze kopiowanie 7,7 MB), pod spodem rysuje się podkład schematyczny, a nie puste tło.

### 3.3 Warstwy nad podkładem (kolejność od dołu)

| Warstwa | Wygląd |
|---|---|
| Utrudnienie (odcinek) | 8 dp `critical`, obrys 1,5 dp `#0B0D10`. Wzór według wiarygodności bez zmian (ciągła, długie kreski, krótkie kreski). |
| Trasa gasnąca | poprzednia trasa: krycie 1→0, kolor → `textDim`, `SzMotion.slow` |
| Trasa bieżąca | 7 dp `primaryButton`, obrys 2 dp `#0B0D10`, zaokrąglone końce |
| Objazd proponowany | 6 dp `accent`, kreski [14, 10], obrys 1,5 dp. Rysuje się wzdłuż ulic przez `SzMotion.routeDraw`: podzbiór punktów według skumulowanej długości plus interpolowany koniec. Animacja tylko przy zmianie, nie przy pierwszej klatce, więc testy i zrzuty widzą stan końcowy. |
| Końce trasy | odbiór: kwadrat 24 dp z `inventory_2_outlined`; cel: `flag_outlined`; jasne na ciemnym |
| Punkty pomocy | krąg 40 dp (cel dotyku 56 dp) w kolorze `surfaceRaised`, ikona rodzaju 22 dp, pierścień 3 dp w kolorze stanu, glif stanu 18 dp w rogu, pod spodem `AgeTag(onMap: true)` na płytce. Moja pozycja nie przesuwa punktów ani etykiet (kropka jest na wierzchu), a z końców trasy oznaczany jest tylko cel (początek to moja pozycja). Etykiety nie mogą na siebie nachodzić; implementator wybiera najprostszy sposób, np. etykieta nad znacznikiem przy bliskim sąsiedzie. Zmiana stanu: D7. |
| Znacznik utrudnienia | kwadrat 36 dp w kolorze raised, ramka 2 dp `critical`, ikona rodzaju, pod nim 3 mini-segmenty wiarygodności (zamyka otwartą sprawę 6 z `STAN-PRAC`) i wiek na płytce |
| Moja pozycja | 18 dp `accent`, pierścień 3 dp `text`, statyczna aureola 40 dp z akcentem 16%. Bez pulsowania. |

**Moment objazdu:**

1. Przychodzi propozycja. Kadr obejmuje obie trasy (jak dziś), przerywana linia objazdu rysuje się w 700 ms, a w doku pojawia się baner.
2. „Jadę objazdem”: stara trasa gaśnie w 250 ms, a objazd przechodzi z linii przerywanej w ciągłą jasną (przenikanie, 250 ms).
3. „Zostaję”: objazd gaśnie w 200 ms.

Niezmienniki z `m6_spec_warstwy_test.dart` zostają: objazd przerywany w kolorze akcentu, bieżąca trasa grubsza i nie w kolorze akcentu.

### 3.4 Warunki odbioru mapy

Mapa jest odebrana, gdy spełnia wszystkie warunki:

- zero żądań sieciowych: test „brak http w `lib/map`”, a na emulatorze w trybie samolotowym żadnych błędów sieci w logcat;
- `flutter test test/map` zielone;
- złote pliki w `test/map/goldens/` zregenerowane świadomie (oba dotyczą podkładu schematycznego);
- zrzut A/D w tym samym kadrze z narzędzia;
- płynność na SM-G990B ocenia człowiek w bramce G1.

### 3.5 Plany B (decyzja właściciela w G1, zgodnie z zasadą „Plan B tylko po pytaniu”)

| Wariant | Kiedy | Koszt |
|---|---|---|
| B1: odchudzony styl wektorowy (ląd, woda, zieleń, główne drogi, mosty, etykiety od z13; bez zabudowy i dróg lokalnych poniżej z15) | podkład wektorowy działa, ale przycina | 15 min |
| B2: dopracowany schematyczny: wielokąt Wisły wyciągnięty jednorazowo z kafli (test Dart dekoduje warstwę `water` i zapisuje ok. 100 punktów do `lib/map/wisla.dart`), hierarchia 5 klas z grubościami, podświetlony most pokazowy (`edge_id` 41521–41526; innych mostów graf nie oznacza nazwami), etykiety 6 kluczowych miejsc z punktów scenariusza | podkład wektorowy nie działa na telefonie | 45 min |

### 3.6 Próba na emulatorze

| Warunki | Wynik |
|---|---|
| AVD `Medium_Phone` (arm64, 1080×2400), APK `--profile --target-platform android-arm64`, `MOCK=true`, rola mieszkańca, podkład `vector` przez tymczasową flagę (cofniętą, w repo bez zmian), **tryb samolotowy włączony** | — |
| Zimny start → mapa pomocy | kafle `darkV4` w pełni narysowane na [zrzucie po 2 s](plan-ui-mobile/emulator_wektor_darkV4_2s.png) (to samo po 4 i 8 s; ikona samolotu na pasku systemu) |
| Dwukrotne stuknięcie (przybliżenie o 2 poziomy) | po 0,4 s nowy poziom narysowany (zabudowa, mosty, Wisła) |
| `logcat` | żadnych błędów ani wyjątków sieci z aplikacji; jedyny adres to lokalny serwis VM trybu profile |
| Etykiety `darkV4` | brak (patrz §3.1) |
| Pamięć emulatora | oba AVD na tej maszynie są prawie pełne (APK debug 173 MB się nie mieści); do zrzutów używać APK profile arm64 (42 MB) |

Emulator na Apple Silicon jest szybszy niż SM-G990B, więc **płynność przesuwania rozstrzyga dopiero G1 na telefonie**. Klatkażu nie mierzyłem: `gfxinfo` nie widzi klatek Fluttera.

## 4. Inwentarz ekranów

Priorytet: 1 to demo na scenie albo slajd, 2 to możliwy slajd albo przygotowanie, 3 to reszta. Czas to praca jednego subagenta.

| # | Ekran (plik) | Demo / prez. | Co nie tak | Stan docelowy | Prio | Czas |
|---|---|---|---|---|---|---|
| 1 | Pasek łączności (`ui/connectivity_bar.dart`) | krok 2, każdy zrzut | zawija się; szara ikona; tryb samolotowy niewyróżniony | 1 linia 56 dp, ikona stanu na kwadracie raised, wartości pogrubione i tabelaryczne, podświetlenie zmiany „W pobliżu” | 1 | 25 min |
| 2 | Nagłówek roli (`ui/role_header.dart`, `app/shell.dart`) | każdy zrzut | zawija się; ikona klucza dominuje | nazwa i pod nią „rola nadana przez sztab · organizacja” | 1 | 15 min |
| 3 | Dolna nawigacja (`app/shell.dart`, nowy `ui/bottom_nav.dart`) | każdy zrzut | domyślny `NavigationBar`, 72 dp | `SzBottomNav` 64 dp, pasek akcentu nad wybraną pozycją | 1 | 20 min |
| 4 | Placówka: Zgłoś potrzebę (`facility/report_need_screen.dart`, `choice_chips.dart`, `ui/product_tile.dart`) | krok 3 | słabe zaznaczenie, szary „Wyślij”, podsumowanie poza ekranem | zaznaczenie accentSubtle; „Na ile wystarczy” jako 5 równych segmentów 56 dp; nad „Wyślij” jedna linia „Woda · 4 palety · 2 h · Pilność: wysoka”. Po drugim dotknięciu „Wyślij” widoczny bez przewijania przy 891 dp | 1 | 50 min |
| 5 | Potwierdzenia pełnoekranowe (`ui/full_screen_confirmation.dart`): „Zapisane.”, „Dostarczono”, „Rola nadana” | kroki 3, 9 | statyczne, bez treści | wejście 250 ms; fakty pod tytułem („Woda · 4 × paleta 500 l · wystarczy na 2 h”); tekst ze spec bez zmian | 1 | 20 min |
| 6 | Kierowca: kolejka i propozycja (`driver/driver_home.dart`) | krok 6 | banery równej wagi; „Przyjmij” ≈ „Odrzuć”; `why` utopione; dok 170 dp | baner wg §2.2, „Dlaczego:” w osobnej linii; dok: etap 64 dp i „Zgłoś utrudnienie” 56 dp; karta bieżąca z osią Skąd → Dokąd i odliczaniem 36 sp | 1 | 60 min |
| 7 | Kierowca: mapa i baner objazdu (`driver/driver_map_screen.dart`, `reroute/reroute_decision.dart`) | krok 7 | mapa 220 dp w karcie; lista utrudnień zabiera ekran | mapa na całą wysokość; płytka „21 min · 9,8 km” na górze; płytka „Utrudnienia: 2” otwiera arkusz; decyzja w doku; ruch objazdu | 1 | 45 min |
| 8 | Mieszkaniec: mapa pomocy (`resident/resident_home.dart`) | krok 9 | mapa w ramce; 200 dp nagłówków; ucięte filtry; nakładające się etykiety | mapa na całą powierzchnię; przełącznik Mapa/Lista i filtry na płytkach nad mapą (przewijane poziomo, bez ucinania); znaczniki wg §3.3 | 1 | 60 min |
| 9 | Baner o odrzuconej fałszywce (nowy `ui/rejection_notice.dart`, `app/shell.dart`) | krok 8 | nie istnieje | `ref.listen` na `syncStatusProvider`; wzrost sumy odrzuceń pokazuje baner z przyczyną (`rejectionLabel`) na 4 s, z wejściem 200 ms | 1 | 30 min |
| 10 | Ikona i ekran startowy (natywne zasoby) | start na scenie, ekran główny | logo Fluttera, biały ekran startowy | D14; adaptive icon (wektor) i PNG dla API < 26; iOS `AppIcon` (1024 i rozmiary z `Contents.json`); tło startowe `#0B0D10` w `values`, `values-night`, `values-v31` i w storyboardzie | 1 | 35 min |
| 11 | Mieszkaniec: Mój telefon (`resident/my_phone_screen.dart`) | krok 8 (możliwe tło) | jedna liczba w ramce, odrzucenia w nawiasie | liczba przekazanych 40 sp; odrzucone jako lista przyczyn z liczbami | 2 | 25 min |
| 12 | Placówka: Moja placówka (`facility/facility_home.dart`) | stan wyjściowy telefonu A | przełączniki i pole tekstowe domyślne | przyciski stanu: zaznaczony = raised i pierścień w kolorze stanu; pole notatki w tokenach | 2 | 30 min |
| 13 | Placówka: Moje zgłoszenia (`facility/my_needs_screen.dart`) | krok 9 („Potwierdź odbiór”) | karta przeładowana | pionowa oś z linią łączącą kroki; odliczanie 28 sp | 2 | 35 min |
| 14 | Uprawnienia (`permissions/permissions_screen.dart`) | przygotowanie telefonów | poza tokenami | `BigActionButton` (główny), lista braków z ikonami, tokeny typografii | 2 | 20 min |
| 15 | Mieszkaniec: lista, szczegóły punktu, komunikaty (`resident_home.dart` lista, `site_detail_screen.dart`, `announcements_screen.dart`) | możliwy slajd | domyślny `AppBar`, karty z ramką | nagłówek ekranu wewnętrznego w tokenach; alarmy wyróżnione ikoną i słowem | 3 | 40 min |
| 16 | Kierowca: szczegóły zadania (`driver/driver_task_details.dart`) | nie | jw. | jw. | 3 | 20 min |
| 17 | Aktywacja i aktywacja demo (`activation/*`) | przygotowanie | domyślny `AppBar` | kod 48 sp tabularny w tokenach | 3 | 20 min |
| 18 | Łączność i diagnostyka (`connectivity/connectivity_screen.dart`) | możliwy slajd o bajtach | długa lista wierszy | trzy liczby kluczowe obok siebie: na łączu, przed kompresją, JSON; reszta bez zmian | 3 | 40 min |
| 19 | Magazynier: 3 ekrany (`warehouse/*`) | telefon D opcjonalny | karty z ramką | spójne z wzornikiem przez tokeny i `Surface` | 3 | 45 min |
| 20 | Ekran błędu startu, `PlannedScreen` | nie | — | bez zmian (tokeny działają same) | — | 0 |

## 5. Pakiety prac

**Zasady wspólne dla każdego pakietu:**

- Pakiet zmienia tylko pliki ze swojego wiersza.
- Nie zmienia tekstów poleceń, liczby dotknięć ani kolejności akcji ze spec 07 §6.
- Nie zmienia nazw typów, których szukają testy: `ChoiceButton`, `BigActionButton`, `AgeTag`, `SztafetaMap`, `SiteMarker`, `ObstructionMarker`, `MyPositionMarker`.
- Styl kodu: Riverpod, polskie teksty i komentarze, tokeny zamiast liczb, bez `!`, bez funkcji pomocniczych w `build`, dartdoc dla widżetów.
- Sprawdzenie: `flutter analyze` (czysto) i `flutter test <katalog pakietu>`.
- Pełnego `flutter test` uruchamia tylko orkiestrator, bo nadpisuje złote pliki. Jeśli pakiet nie zmienia mapy, właściciel cofa je komendą `git restore mobile/test/map/goldens`.

| Pakiet | Pliki (rozłączne) | Zależy od | Kryteria odbioru | Czas |
|---|---|---|---|---|
| **P0a Tokeny i komponenty** (wzornik) | `lib/ui/*` (wszystkie pliki z §2.2, w tym nowe `decision_banner.dart`, `bottom_nav.dart`, `map_plate.dart`), `lib/ui/gallery_screen.dart`, `lib/app/shell.dart`, `lib/features/driver/driver_widgets.dart` (tylko usunięcie przeniesionych klas) | — | zrzut wzornika i 3 ekranów z narzędzia; tabela kontrastów jak w §2.1; w zmienionych plikach nie ma liczb poza tokenami (grep); `gallery_test` (360 dp, skala 1,3, bez przepełnień), `age_tag_test` i `test/features` zielone | 75 min |
| **P0b Mapa** (wzornik) | `lib/map/*` (nowe `map_style.dart`, `map_markers.dart`, `route_transition.dart`), domyślny podkład `vector`, `test/map/goldens/*`, `test/map/*` (tylko aktualizacje) | — (kolory map z §2.1 może wpisać tymczasowo lokalnie, a po P0a przepiąć na `SzMapColors`) | §3.4; zrzut A/D w tym samym kadrze; animacja objazdu widoczna na emulatorze (nagranie `adb shell screenrecord`, 10 s) | 90 min |
| **P5 Ikona i ekran startowy** | `android/app/src/main/res/**`, `ios/Runner/Assets.xcassets/AppIcon.appiconset/*`, `ios/Runner/Base.lproj/LaunchScreen.storyboard`; skrypt renderujący poza `mobile/test` | — | zrzut ekranu głównego Androida z ikoną; zimny start bez białego błysku w trybie jasnym systemu; `plutil -lint` storyboardu; `Contents.json` poprawny | 35 min |
| **P0c Ekran z demo: mapa kierowcy** | `features/driver/driver_map_screen.dart`, `features/driver/reroute/reroute_decision.dart` | P0a, P0b | zrzut ekranu przed i po „Jadę objazdem”; 1 dotknięcie; `test/features/driver/m11_spec_baner_test.dart`, `reroute_ui_test.dart` zielone | 40 min |
| **G1** | akceptacja wzornika i próba podkładu na SM-G990B | P0a, P0b, P0c, P5 | decyzja właściciela | 20 min |
| **P1 Kierowca** | `features/driver/driver_home.dart`, `driver_task_details.dart`, `driver_widgets.dart` | G1 | zrzuty kolejki z propozycją i bez; „Przyjmij”, „Odebrano”, „Zgłoś utrudnienie” po 1 dotknięciu; `driver_screens_test` zielone | 60 min |
| **P2 Placówka** | `features/facility/*` (bez `urgency_rule.dart`) | G1 | zrzut każdego z 3 dotknięć (Woda → 2 h → Wyślij) i potwierdzenia; „Wyślij” widoczny bez przewijania; `facility_test` zielone | 60 min |
| **P3 Mieszkaniec** | `features/resident/*` | G1 | zrzut mapy w kadrze startowym bez nachodzących etykiet; zmiana stanu punktu z pierścieniem (nagranie); `resident_test` zielone | 70 min |
| **P4 Wspólne** | `features/permissions/permissions_screen.dart`, `features/activation/*`, `lib/ui/rejection_notice.dart` (nowy), `lib/app/shell.dart` (podpięcie banera) | G1 (po P0a, bo `shell.dart`) | zrzut uprawnień i aktywacji; baner fałszywki na emulatorze po „Wyślij fałszywkę”; `activation_test`, `test/app` zielone | 50 min |
| **P6 Magazynier i diagnostyka** | `features/warehouse/*`, `features/connectivity/connectivity_screen.dart` | G1 | zrzuty; `warehouse_test`, `connectivity_test`, `connectivity_fields_test` zielone | 60 min |
| **P7 Ruch: przestawianie listy** | `lib/ui/reorder_list.dart` (nowy), `features/facility/my_needs_screen.dart` (po P2) | P2 | nagranie: karta przesuwa się w 250 ms po wzroście pilności | 45 min |
| **P8 Integracja i QA** (orkiestrator) | brak nowych plików; ewentualnie drobne poprawki zgłoszone w G2 | wszystkie | `flutter analyze` czysto; pełny `flutter test`: 624 ± zmiany, 8 pominiętych, ten sam 1 czerwony; świadoma decyzja o złotych plikach; `flutter build apk` (debug); `flutter build ios --debug --no-codesign` kompiluje | 45 min |

**Przegląd:** P0b (mapa) i P0a recenzuje inny agent niż wykonawca, zgodnie z zasadą z `STAN-PRAC` §2. Reszta przechodzi przez szybki przegląd orkiestratora na zrzutach.

**Commity** (właściciel, jawne ścieżki, bez `git add -A`): po jednym na pakiet. P0b ma dwa: najpierw styl i warstwy, potem domyślny podkład wektorowy i złote pliki, żeby dało się cofnąć samą decyzję D1. P5 to osobny commit, bo dotyka zasobów natywnych iOS i Androida.

## 6. Harmonogram (od 03:00 do 12:00)

| Godzina | Co | Bramka |
|---|---|---|
| 03:00–03:15 | Właściciel: decyzje D1–D14, odpowiedzi na pytania, gałąź `ui-mobile` | — |
| 03:15–04:45 | Fala 1 równolegle: **P0a ‖ P0b ‖ P5** | — |
| 04:45–05:25 | **P0c** (mapa kierowcy z banerem objazdu); recenzja P0a i P0b | — |
| 05:25–05:45 | **G1: akceptacja wzornika.** Zrzuty wzornika i 3 ekranów, APK na SM-G990B: przesuwanie mapy, pierwszy kadr, ikona, ekran startowy. Decyzja: podkład wektorowy albo B1/B2 | **G1** |
| 05:45–07:30 | Fala 2 równolegle: **P1 ‖ P2 ‖ P3 ‖ P4** | — |
| 07:30–08:30 | Fala 3: **P6 ‖ P7**, poprawki z G1 | — |
| 08:00–08:30 | **G2: prawdziwe telefony** (równolegle z falą 3, która nie dotyczy ekranów ze sceny). Oba Samsungi w trybie samolotowym z Bluetooth, pełna ścieżka kroków 3 → 6 → 7 → 8 → 9, ekran przez scrcpy na projektorze albo dużym monitorze, czytelność z 4–5 m | **G2** |
| 08:30–09:00 | **P8** integracja i QA | — |
| **09:00** | **G3: zamrożenie UI.** Od tej chwili tylko poprawki błędów blokujących pokaz | **G3** |
| 09:00–10:15 | próba pokazu, nagranie zapasowe, zrzuty do prezentacji z prawdziwego przebiegu | — |
| 10:15–11:30 | slajdy, zrzut do README | — |
| 11:45 | wysyłka prezentacji | — |

## 7. Ryzyka i plany B

| Ryzyko | Skutek | Zapobieganie / plan B |
|---|---|---|
| Podkład wektorowy przycina na SM-G990B albo długo ładuje pierwszy kadr | mapa na scenie szarpie | tryb `raster`, pamięć podręczna plików, zaślepka schematyczna, rozgrzewka przed pokazem; w G1 decyzja: B1 (15 min) albo B2 (45 min) |
| Pierwsze uruchomienie kopiuje 7,7 MB | kilka sekund bez kafli | zaślepka schematyczna; przed pokazem raz otworzyć mapę |
| Testy przestają przechodzić po zmianie struktury | czerwone CI przed oddaniem | nazwy typów i teksty poleceń bez zmian; testy aktualizowane bez zmiany sensu (np. liczba `Container` w `age_tag_test`); każdy pakiet uruchamia swój katalog testów |
| Pełny `flutter test` nadpisuje PNG w `test/map/goldens/` | przypadkowy commit złotych plików | pełny test uruchamia tylko orkiestrator; właściciel robi `git restore mobile/test/map/goldens`, chyba że pakiet P0b lub P8 je celowo odświeża |
| Kafle wektorowe w teście z udawanym czasem są niestabilne (w próbie `CancellationException` po dopasowaniu kadru) | migający test | zostaje istniejący `vector_map_widget_test`; złotego pliku podkładu wektorowego w zestawie nie dodajemy; zrzuty wektorowe tylko narzędziem |
| Rozrost zakresu | brak czasu na nagranie | bramka G1 przed powielaniem; ramy czasowe w tabeli; lista cięć w §8; zakaz nowych pakietów |
| iOS się psuje | utrata wersji iOS | zmiany w Dart są wspólne; P5 dotyka katalogu ikon i storyboardu, więc w P8 `flutter build ios --debug --no-codesign`; gałąź od `ios-nearby` |
| Dwóch agentów edytuje ten sam plik | konflikt i zgubione zmiany | rozłączne zbiory w §5; `shell.dart` najpierw w P0a, potem tylko w P4 |
| Czytelność przez scrcpy | jury nie odczyta treści 16 sp | w G2 test z 4–5 m; na telefonie projekcyjnym skala czcionki systemu 1,15 (testy sprawdzają 1,3 bez przepełnień); scrcpy w pełnym ekranie, pionowo |
| Zrzuty z MOCK mają trasy w linii prostej | sztuczna mapa na slajdach | zrzuty z prawdziwego przebiegu (pytanie P2) |
| Flutter 3.44.1 na tej maszynie przy każdym buildzie przepisuje `mobile/pubspec.lock` (wersje przypięte do SDK) i dopisuje flagi migratora do `android/gradle.properties` | przypadkowy commit zmian toolchainu | nie dodawać tych plików do commitów UI; po sesji przywracam je do HEAD. Na dłuższą metę: jedna wersja Fluttera na maszynach (poza zakresem) |
| Pierwszy build Androida na tej maszynie trwał 16 min (pobranie Gradle 8.12 i zależności) | opóźnienie G1 | już zrobione; kolejne buildy są przyrostowe (APK profile ok. 2 min) |

## 8. Lista cięć (od pierwszego do odcięcia)

1. P7: przestawianie listy (na telefonie moment nie występuje w scenariuszu demo).
2. P6: magazynier i diagnostyka (tokeny i tak zmienią ich wygląd).
3. Ekrany 15–17 z inwentarza (szczegóły, komunikaty, aktywacja).
4. Unikanie nakładania etykiet znaczników (zostaje płytka pod etykietą).
5. Podświetlanie liczby „W pobliżu” w pasku łączności.
6. `SzBottomNav` (zostaje `NavigationBar` z motywem 64 dp).
7. Rysowanie objazdu w 700 ms (zostaje gaśnięcie i przejście linii przerywanej w ciągłą).

**Nie tniemy:** tokenów, stylu mapy, pełnoekranowej mapy kierowcy z banerem, zgłoszenia potrzeby, mapy mieszkańca, banera o fałszywce, paska łączności, ikony i ekranu startowego.

## 9. Pytania do właściciela

| # | Pytanie | Rekomendacja |
|---|---|---|
| P1 | Kto wykonuje pakiety (pole „[UZUPEŁNIJ]”)? | orkiestrator i 4 subagenci Sonnet, jedno drzewo robocze, rozłączne pliki (Z2) |
| P2 | Skąd zrzuty na slajdy: z prawdziwego przebiegu czy z `MOCK=true`? | z prawdziwego przebiegu po G3. Jeśli zabraknie czasu: zgoda na poprawienie tras w `lib/mock/mock_repository.dart`, żeby szły po grafie (katalogu nie ma ani na liście dozwolonych, ani zakazanych) |
| P3 | Czy zmieniamy paletę mapy w panelu webowym (woda i zieleń, 2 wartości w `web/src/map/style.ts`)? | tak, 5 minut, osobny commit. Dziś woda w panelu ma kontrast 1,03:1 |
| P4 | Czy w G1 będzie podłączony SM-G990B (USB, debugowanie)? | tak, ok. 05:25. To słabszy z dwóch telefonów i rozstrzyga D1 |
| P5 | Czy baner o fałszywce (D13) ma się pojawiać na wszystkich telefonach, czy tylko u mieszkańca? | na wszystkich: spec mówi „telefony” |

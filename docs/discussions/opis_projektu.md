# Koncepcja systemu komunikacji i koordynacji logistyki kryzysowej

## 1. Motywacja i kontekst problemu
W standardowych warunkach, gdy dostępny jest zasięg sieci, informowanie ludności (np. o ewakuacji) lub zlecanie zadań firmom logistycznym nie stanowi problemu — podobnie w przypadku kryzysów, które można przewidzieć z wyprzedzeniem (np. powódź wynikająca z prognoz pogody). 

Problem pojawia się w sytuacjach nagłych i nieprzewidywalnych, takich jak przerwanie zapory ziemnej w Ząbkach Zdroju podczas powodzi w okolicach Wrocławia, co doprowadziło do nieoczekiwanych konsekwencji. W takich warunkach może dojść do zerwania łączności i utraty dostępu do sieci, mimo że przekazywanie informacji pozostaje kluczowe. Dodatkowym problemem jest obecny stan infrastruktury kryzysowej, np. schronów w Polsce, które obecnie nie spełniają swojej funkcji.

---

## 2. Ogólna architektura i założenia
* **Centralna baza danych:** System opiera się na centralnej bazie danych. Docelowo dane mogą być przechowywane w kilku miejscach ze względów bezpieczeństwa, jednak w przykładowym projekcie baza będzie znajdować się w jednym miejscu.
* **Jednostka centralna (sztab / rząd):** Odpowiada za monitorowanie kluczowych obiektów (takich jak schrony, magazyny, punkty pomocy, szpitale), rozróżnianie na poziomie centralnym, kto i jakie zadania ma wykonać, oraz koordynację działań.
* **Założenie o skali kryzysu:** System zakłada, że tragedia dotyka określonego regionu, a nie całego kraju. Dzięki temu jednostka centralna jest w stanie komunikować się ze spedycją znajdującą się poza strefą awarii.

---

## 3. Zastosowanie poboczne: Komunikacja z ludnością i status obiektów
* **Aktualizacja danych przez obiekty:** Nie tylko jednostka centralna zarządza mapą punktów — osoby odpowiedzialne za konkretne obiekty (np. szpitale, schrony) mogą samodzielnie aktualizować podstawowe informacje, takie jak dostępność miejsc w schronach.
* **Propagacja informacji bez sieci:** Osoby znajdujące się w strefie bez zasięgu (szczególnie w dużych miastach) przebywają w pobliżu innych osób z telefonami. Osoba znajdująca się na skraju strefy, mająca jeszcze resztki dostępu do internetu, pobiera dane i przesyła je dalej do najbliższych urządzeń bez użycia internetu, propagując informacje w głąb strefy.
* **Świeżość danych:** Wszystkie przekazywane informacje są oznaczane znacznikiem czasu (*timestamp*), dzięki czemu odbiorca wie, jak dawno temu dana informacja została wygenerowana i na ile jest aktualna.

---

## 4. Zastosowanie główne: Logistyka kryzysowa i spedycja
Głównym celem systemu jest spięcie ośrodków potrzebujących pomocy (np. szpitali) z systemem centralnym i firmami transportowymi, aby kierowcy dokładnie wiedzieli, co, jak i gdzie mają przewieźć.

1. **Zgłaszanie zapotrzebowania:** Mimo że system zna bazowy stan ośrodków, w trakcie kryzysu musi otrzymać informację, czy dany obiekt nie potrzebuje pilnego wsparcia (np. więcej paliwa do agregatów prądotwórczych lub innych zapasów). Nawet przy braku zasięgu informacja ta musi trafić do systemu centralnego.
2. **Dysponowanie transportu:** Po otrzymaniu zgłoszenia system centralny kieruje zlecenie (zwrot) do jednostek/firm spedycyjnych mogących zapewnić transport pomiędzy magazynami a konkretnym punktem, jednocześnie informując ten punkt o planowanym czasie dostawy.
3. **Współpraca z firmami spedycyjnymi:** System centralny nie komunikuje się bezpośrednio z kierowcami, lecz za pośrednictwem firm. Część firm powinna zostać objęta dedykowanym programem, w ramach którego otrzymają aplikację zapewniającą możliwie niezawodną komunikację.

---

## 5. Rozwiązania techniczne i wyzwania w komunikacji offline

### Kanały komunikacji
* **Standardowa sieć (internet):** Używana tam, gdzie zasięg jest dostępny (centrala, firmy spedycyjne, urządzenia na skraju strefy).
* **Sieć typu Mesh:** Przekazywanie danych bezpośrednio między urządzeniami bez udziału internetu. Kwestia konkretnego protokołu (BLE / Bluetooth czy natywne mechanizmy systemowe dostępne na Androidzie lub iOS) pozostaje na ten moment otwarta.
* **LoRa (rozwinięcie koncepcyjne):** W koncepcji pojawia się jako potencjalny dodatkowy kanał przesyłania informacji z odciętych punktów. Na obecnym etapie projektu nie będzie jednak wykorzystywana ze względu na brak sprzętu.

### Problem lokalizacji i komunikacji z kierowcą na trasie
Utrata zasięgu następuje zazwyczaj nie w mieście, lecz na trasie.
* **Działanie GPS:** GPS jest systemem pasywnym, więc kierowca cały czas odbiera sygnał i zna swoją pozycję. Jeśli otrzyma trasę z wyprzedzeniem, będzie wiedział, jak jechać. Centrala nie zna jednak jego bieżącej pozycji — wie jedynie, w jakim miejscu i kiedy utracono zasięg oraz jaką trasą kierowca najprawdopodobniej jedzie.
* **Dostarczanie komunikatów i informacji zwrotnej:** Przeszukiwanie wszystkich telefonów w sieci mesh w celu znalezienia konkretnego kierowcy jest problematyczne. Ponieważ jednak centrala zna przybliżony obszar, w którym kierowca powinien się znajdować, informacje wysyłane są do innych użytkowników (ludzi, mijanych samochodów) znajdujących się w okolicy lub zmierzających w jego stronę.
* **Pętla zwrotna:** Zakłada się, że kierowca będzie wymijał inne pojazdy, co pozwoli dostarczyć mu wytyczne, a następnie odebrać od niego odpowiedź, która przez innych uczestników ruchu wróci do strefy z internetem i trafi do centrali.

---

## 6. Kwestie otwarte i do weryfikacji
* **Obecne procedury w jednostkach krytycznych:** Należy sprawdzić, w jaki sposób szpitale i podobne jednostki obecnie rozwiązują kwestię raportowania i komunikacji w sytuacjach awaryjnych.
* **Wybór technologii Mesh:** Podjęcie decyzji między wykorzystaniem BLE a natywnymi protokołami komunikacji bezpośredniej na systemy Android / iOS.

---

## 7. Pomysł na prezentację projektu
W celu zobrazowania działania systemu warto przygotować animację lub infografikę:
* Na ekranie widoczna jest kropka (symbolizująca podróżującego kierowcę/użytkownika) oraz wyznaczona strefa braku zasięgu.
* Kropka wchodzi w strefę braku zasięgu, przez co bezpośredni kontakt z nią zostaje utracony.
* Animacja pokazuje innych uczestników (ludzi wchodzących w ten obszar i wychodzących z niego), dzięki którym system jest w stanie mimo wszystko wydobyć informację od osoby znajdującej się w strefie bez sieci.
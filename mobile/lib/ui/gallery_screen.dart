// WZORNIK: jeden ekran ze wszystkimi tokenami i komponentami we wszystkich wariantach.
// Uruchamiany przez --dart-define=GALLERY=true. Oglądany na bramce G1, zanim styl zostanie powielony.

import 'package:flutter/material.dart';

import '../app/theme_choice.dart';
import '../contracts/models.dart';
import 'ui.dart';

/// Wzornik SZTAFETY: tokeny, komponenty i ich stany na jednej przewijanej liście.
class GalleryScreen extends StatelessWidget {
  const GalleryScreen({super.key});

  /// Wysokość podglądu potwierdzenia pełnoekranowego w liście.
  static const double _confirmationPreviewHeight = 480;

  static const _facilityNav = [
    SzNavItem(label: 'Placówka', icon: Icons.local_hospital_outlined),
    SzNavItem(label: 'Zgłoś', icon: Icons.add_circle_outline),
    SzNavItem(label: 'Zgłoszenia', icon: Icons.timeline_outlined),
    SzNavItem(label: 'Mapa', icon: Icons.map_outlined),
    SzNavItem(label: 'Komunikaty', icon: Icons.campaign_outlined),
  ];

  static const _warehouseNav = [
    SzNavItem(label: 'Magazyn', icon: Icons.warehouse_outlined),
    SzNavItem(label: 'Inwentaryzacja', icon: Icons.fact_check_outlined),
    SzNavItem(label: 'Do wydania', icon: Icons.outbox_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();

    return Scaffold(
      appBar: AppBar(title: const Text('Wzornik SZTAFETA')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: SzSpace.s48),
          children: [
            _section('Wygląd (motyw)'),
            _padded(const ThemeChoiceSelector()),

            _section('Kolory'),
            _padded(const _Swatches()),

            _section('Typografia (Inter, cyfry tabelaryczne)'),
            _padded(const _TypeScale()),

            _section('Powierzchnie (poziom odcieniem)'),
            _padded(const _Surfaces()),

            _section('Pasek łączności'),
            _bar(
              'Zwykły',
              SyncStatus(lastServerContact: _ago(now, const Duration(minutes: 2)), peersInRange: 3, pendingOut: 4),
              now,
            ),
            _bar('Brak serwera', const SyncStatus(peersInRange: 1, pendingOut: 7), now),
            _bar(
              'Serwer odcięty (demo)',
              SyncStatus(lastServerContact: _ago(now, const Duration(minutes: 9)), serverCut: true, peersInRange: 2),
              now,
            ),
            _bar('Tryb samolotowy', const SyncStatus(airplaneMode: true, peersInRange: 2), now),
            _bar('Samolot, Bluetooth wyłączony', const SyncStatus(airplaneMode: true, bluetoothOn: false), now),
            _bar(
              'Brak lokalizacji',
              SyncStatus(lastServerContact: _ago(now, const Duration(minutes: 1)), locationOn: false),
              now,
            ),

            _section('Odrzucony komunikat (RejectionNotice)'),
            const RejectionNotice(count: 1, reason: 'nieważny podpis'),
            const SizedBox(height: SzSpace.s8),
            const RejectionNotice(count: 3, reason: 'nieważny podpis, nieznany autor'),

            _section('Nagłówek roli (RoleHeader)'),
            const RoleHeader(
              identity: Identity(
                role: Role.driver,
                name: 'K3 · Marek Wójcik',
                subjectId: 3,
                grantedBy: 'sztab',
                orgName: 'SpedPol',
              ),
              trailing: _KeyButton(),
            ),
            const RoleHeader(
              identity: Identity(role: Role.facility, name: 'Szpital Praski', subjectId: 1, grantedBy: 'sztab'),
              trailing: _KeyButton(),
            ),
            const RoleHeader(
              identity: Identity(
                role: Role.warehouse,
                name: 'Magazynier W1 Odolany',
                subjectId: 10,
                grantedBy: 'sztab',
              ),
            ),
            const RoleHeader(identity: Identity.resident, trailing: _KeyButton()),

            _section('Dolna nawigacja (SzBottomNav)'),
            SzBottomNav(items: _facilityNav, selectedIndex: 1, onSelected: _ignoreIndex),
            const SizedBox(height: SzSpace.s8),
            SzBottomNav(items: _warehouseNav, selectedIndex: 0, onSelected: _ignoreIndex),

            _section('Baner decyzji (DecisionBanner)'),
            _padded(
              DecisionBanner(
                icon: Icons.add_task_outlined,
                title: 'Propozycja Z-104',
                detail: '6 × Woda · W1 Odolany → Szpital Praski',
                why: 'Najbliższy pojazd z wolnym miejscem; magazyn W1 jest po drodze do Szpitala Praskiego.',
                info: InfoVM(at: _ago(now, const Duration(minutes: 3)), authorLabel: 'Sztab', via: Via.server),
                positiveLabel: 'Przyjmij',
                onPositive: _noop,
                negativeLabel: 'Odrzuć',
                onNegative: _noop,
              ),
            ),
            const SizedBox(height: SzSpace.s12),
            _padded(
              DecisionBanner(
                icon: Icons.alt_route_outlined,
                title: 'Objazd: +7 min',
                detail: 'Omija: zablokowany most. Zgłoszenie: 2 osoby, prawdopodobne, sprzed 12 min.',
                info: InfoVM(at: _ago(now, const Duration(minutes: 12)), authorLabel: 'K2', via: Via.nearby),
                positiveLabel: 'Jadę objazdem',
                onPositive: _noop,
                negativeLabel: 'Zostaję',
                onNegative: _noop,
              ),
            ),
            const SizedBox(height: SzSpace.s12),
            _padded(const StateNotice(icon: Icons.inbox_outlined, text: 'Brak zadań. Propozycje pojawią się tutaj.')),

            _section('Przyciski akcji'),
            _padded(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BigActionButton(label: 'Przyjmij', icon: Icons.check_outlined, onPressed: _noop),
                  const SizedBox(height: SzSpace.s12),
                  BigActionButton(label: 'Odrzuć propozycję', variant: BigActionVariant.secondary, onPressed: _noop),
                  const SizedBox(height: SzSpace.s12),
                  BigActionButton(
                    label: 'Zgłoś utrudnienie',
                    icon: Icons.report_outlined,
                    variant: BigActionVariant.danger,
                    onPressed: _noop,
                  ),
                  const SizedBox(height: SzSpace.s12),
                  const BigActionButton(label: 'Wyślij (nieaktywny)', icon: Icons.send_outlined, onPressed: null),
                ],
              ),
            ),

            _section('Wiek i źródło (AgeTag)'),
            _padded(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _labeled('< 5 min', AgeTag(at: _ago(now, const Duration(minutes: 2)), via: Via.server, now: now)),
                  _labeled('5–30 min', AgeTag(at: _ago(now, const Duration(minutes: 12)), via: Via.nearby, now: now)),
                  _labeled(
                    '30 min – 2 h',
                    AgeTag(at: _ago(now, const Duration(minutes: 50)), via: Via.nearby, now: now),
                  ),
                  _labeled('> 2 h', AgeTag(at: _ago(now, const Duration(hours: 3)), via: Via.nearby, now: now)),
                  _labeled(
                    'To urządzenie',
                    AgeTag(at: _ago(now, const Duration(seconds: 20)), via: Via.local, now: now),
                  ),
                ],
              ),
            ),

            _section('Nad mapą (MapPlate, AgeTag na płytce)'),
            _padded(_MapPlates(now: now)),

            _section('Wiarygodność (CredibilityBar)'),
            _padded(
              const Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CredibilityBar(level: CredibilityLevel.unconfirmed, confirmations: 1),
                  SizedBox(height: SzSpace.s12),
                  CredibilityBar(level: CredibilityLevel.probable, confirmations: 3),
                  SizedBox(height: SzSpace.s12),
                  CredibilityBar(level: CredibilityLevel.confirmed, confirmations: 6),
                ],
              ),
            ),

            _section('Pilność (UrgencyTag)'),
            _padded(
              Wrap(
                spacing: SzSpace.s24,
                runSpacing: SzSpace.s12,
                children: Urgency.values.map((u) => UrgencyTag(urgency: u)).toList(),
              ),
            ),

            _section('Dostępność (AvailabilityChip)'),
            _padded(
              Wrap(
                spacing: SzSpace.s24,
                runSpacing: SzSpace.s12,
                children: [
                  ...Availability.values.map((a) => AvailabilityChip(availability: a)),
                  const AvailabilityChip(availability: null),
                ],
              ),
            ),

            _section('Produkty (ProductTile)'),
            _padded(const _ProductGrid()),

            _section('Rodzaje punktów i utrudnień'),
            _padded(
              Wrap(
                spacing: SzSpace.s16,
                runSpacing: SzSpace.s12,
                children: [
                  ...SiteKind.values.map((k) => _IconLabel(icon: siteKindIcon(k), label: siteKindLabel(k))),
                  ...ObstructionKind.values.map(
                    (k) => _IconLabel(icon: obstructionKindIcon(k), label: obstructionKindLabel(k)),
                  ),
                ],
              ),
            ),

            _section('Odliczanie (Countdown)'),
            _padded(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _labeled(
                    'Główne (36 sp), zostało 1 h 25 min',
                    Countdown(deadline: now.add(const Duration(minutes: 85, seconds: 9)), extraLarge: true, now: now),
                  ),
                  _labeled(
                    'Duże (28 sp), poniżej 15 min',
                    Countdown(deadline: now.add(const Duration(minutes: 9, seconds: 30)), large: true, now: now),
                  ),
                  _labeled(
                    'Po terminie',
                    Countdown(deadline: now.subtract(const Duration(minutes: 3, seconds: 12)), now: now),
                  ),
                  _labeled('Na żywo (co sekundę)', Countdown(deadline: now.add(const Duration(hours: 2, minutes: 5)))),
                ],
              ),
            ),

            _section('Wiersze informacji (InfoRow)'),
            InfoRow(
              icon: Icons.place_outlined,
              label: 'Dokąd',
              value: 'Szpital Praski',
              footer: AgeTag(at: _ago(now, const Duration(minutes: 4)), via: Via.server, now: now),
            ),
            const InfoRow(icon: Icons.call_outlined, label: 'Kontakt', value: 'dyżurny 22 555 01 01'),
            InfoRow(
              icon: Icons.inventory_2_outlined,
              label: 'Stan magazynu',
              value: 'Woda: 40 · dostępne 34',
              footer: AgeTag(at: _ago(now, const Duration(hours: 3)), via: Via.local, now: now),
              onTap: _noop,
            ),

            _section('Przykład karty'),
            _padded(
              Surface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const UrgencyTag(urgency: Urgency.critical),
                    const SizedBox(height: SzSpace.s8),
                    const Text('6 × Woda', style: SzText.number),
                    const Text('W1 Odolany → Szpital Praski', style: SzText.body),
                    const SizedBox(height: SzSpace.s12),
                    Countdown(deadline: now.add(const Duration(minutes: 85)), now: now),
                    const SizedBox(height: SzSpace.s8),
                    AgeTag(at: _ago(now, const Duration(minutes: 20)), via: Via.server, now: now),
                  ],
                ),
              ),
            ),

            _section('Pola i przełączniki (motyw)'),
            _padded(const _Controls()),

            _section('Potwierdzenie na pełnym ekranie'),
            _padded(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: _confirmationPreviewHeight,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: SzRadius.normalAll,
                        border: Border.all(color: SzColors.border),
                      ),
                      child: ClipRRect(
                        borderRadius: SzRadius.normalAll,
                        child: FullScreenConfirmation(
                          title: 'Zapisane.',
                          facts: const ['Woda · 4 × paleta 500 l', 'wystarczy na 2 h'],
                          detail: 'Wyślemy, gdy pojawi się łączność.',
                          continueLabel: 'Nowe zgłoszenie',
                          onContinue: _noop,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: SzSpace.s12),
                  const _ShowConfirmationButton(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static DateTime _ago(DateTime now, Duration d) => now.subtract(d);

  static void _noop() {}

  static void _ignoreIndex(int _) {}

  static Widget _section(String title) => _padded(SectionHeader(title));

  static Widget _padded(Widget child) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16),
    child: child,
  );

  static Widget _bar(String caption, SyncStatus status, DateTime now) => Padding(
    padding: const EdgeInsets.only(bottom: SzSpace.s16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(SzSpace.s16, 0, SzSpace.s16, SzSpace.s4),
          child: Text(caption, style: SzText.caption),
        ),
        ConnectivityBarView(status: status, now: now, onTap: _noop, onEnableBluetooth: _noop, onEnableLocation: _noop),
      ],
    ),
  );

  static Widget _labeled(String label, Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: SzSpace.s12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: SzText.caption),
        const SizedBox(height: SzSpace.s4),
        child,
      ],
    ),
  );
}

/// Przycisk aktywacji w nagłówku roli (jak w powłoce): mała ikona, cel dotyku 56 dp.
class _KeyButton extends StatelessWidget {
  const _KeyButton();

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Aktywacja urządzenia',
      iconSize: SzSize.iconSmall,
      color: SzColors.textSecondary,
      constraints: const BoxConstraints(minWidth: SzSize.touch, minHeight: SzSize.touch),
      icon: const Icon(Icons.vpn_key_outlined),
      onPressed: () {},
    );
  }
}

/// Otwiera potwierdzenie na całym ekranie (z animacją wejścia).
class _ShowConfirmationButton extends StatelessWidget {
  const _ShowConfirmationButton();

  @override
  Widget build(BuildContext context) {
    return BigActionButton(
      label: 'Pokaż na całym ekranie',
      variant: BigActionVariant.secondary,
      onPressed: () =>
          FullScreenConfirmation.show(context, title: 'Rola nadana przez sztab', detail: 'Kierowca K3 · SpedPol'),
    );
  }
}

class _Swatches extends StatelessWidget {
  const _Swatches();

  static const double _swatchSize = 40;

  static const _items = <(String, Color)>[
    ('Tło', SzColors.background),
    ('Powierzchnia', SzColors.surface),
    ('Powierzchnia wyżej', SzColors.surfaceRaised),
    ('Obramowanie', SzColors.border),
    ('Obramowanie mocne', SzColors.borderStrong),
    ('Tekst', SzColors.text),
    ('Tekst drugorzędny', SzColors.textSecondary),
    ('Tekst przygaszony', SzColors.textDim),
    ('Akcent', SzColors.accent),
    ('Tło zaznaczenia', SzColors.accentSubtle),
    ('Płytka na mapie (88%)', SzColors.scrim),
    ('Krytyczny', SzColors.critical),
    ('Ostrzeżenie', SzColors.warning),
    ('Pozytywny', SzColors.positive),
    ('Główny przycisk', SzColors.primaryButton),
  ];

  static String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  @override
  Widget build(BuildContext context) {
    return Column(
      children: _items
          .map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: SzSpace.s8),
              child: Row(
                children: [
                  SizedBox.square(
                    dimension: _swatchSize,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: item.$2,
                        borderRadius: SzRadius.smallAll,
                        border: Border.all(color: SzColors.textDim),
                      ),
                    ),
                  ),
                  const SizedBox(width: SzSpace.s12),
                  Expanded(child: Text(item.$1, style: SzText.body)),
                  const SizedBox(width: SzSpace.s8),
                  Text(_hex(item.$2), style: SzText.caption),
                ],
              ),
            ),
          )
          .toList(),
    );
  }
}

class _TypeScale extends StatelessWidget {
  const _TypeScale();

  static const _samples = <(String, TextStyle, String)>[
    ('Display 40', SzText.display, '12:08:41'),
    ('Liczba kluczowa duża 36', SzText.numberLarge, '21 min'),
    ('Liczba kluczowa 28', SzText.number, '1 234 567'),
    ('Nagłówek 24', SzText.headline, 'Kolejka zadań'),
    ('Tytuł 20', SzText.title, 'Szpital Praski'),
    ('Treść 16', SzText.body, 'Dostarcz 6 palet wody do 14:30.'),
    ('Treść 16 pogrubiona', SzText.bodyStrong, 'Przyjmij'),
    ('Etykieta 14', SzText.label, 'Serwer: 2 min temu'),
    ('Etykieta mocna 14 (słowo stanu)', SzText.labelStrong, 'Ograniczone'),
    ('Nagłówek sekcji 14', SzText.sectionLabel, 'NASTĘPNE'),
    ('Opis 14', SzText.caption, 'Cyfry tabelaryczne: 111 000 / 888 000'),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _samples
          .map(
            (s) => Padding(
              padding: const EdgeInsets.only(bottom: SzSpace.s12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.$1, style: SzText.caption),
                  Text(s.$3, style: s.$2),
                ],
              ),
            ),
          )
          .toList(),
    );
  }
}

/// Poziomy powierzchni: karta, wyżej, karta ze stanem (ramka na życzenie).
class _Surfaces extends StatelessWidget {
  const _Surfaces();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Surface(child: Text('Karta (base): bez ramki, odcień surface', style: SzText.body)),
        SizedBox(height: SzSpace.s12),
        Surface(
          tone: SurfaceTone.raised,
          child: Text('Wyżej (raised): element wyróżniony, płytka', style: SzText.body),
        ),
        SizedBox(height: SzSpace.s12),
        Surface(
          borderColor: SzColors.warning,
          child: Text('Ramka na życzenie: stan albo element interaktywny', style: SzText.body),
        ),
      ],
    );
  }
}

/// Płytki nad mapą na tle podkładu: podsumowanie trasy, liczba utrudnień, wiek na płytce.
class _MapPlates extends StatelessWidget {
  const _MapPlates({required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(color: SzMapColors.earth, borderRadius: SzRadius.normalAll),
      child: Padding(
        padding: const EdgeInsets.all(SzSpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const MapPlate(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.route_outlined, size: SzSize.icon, color: SzColors.accent),
                  SizedBox(width: SzSpace.s8),
                  Text('21 min', style: SzText.number),
                  SizedBox(width: SzSpace.s8),
                  Text('9,8 km', style: SzText.body),
                ],
              ),
            ),
            const SizedBox(height: SzSpace.s12),
            const MapPlate(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.report_outlined, size: SzSize.iconSmall, color: SzColors.critical),
                  SizedBox(width: SzSpace.s8),
                  Text('Utrudnienia: 2', style: SzText.labelStrong),
                ],
              ),
            ),
            const SizedBox(height: SzSpace.s12),
            Wrap(
              spacing: SzSpace.s8,
              runSpacing: SzSpace.s8,
              children: [
                AgeTag(at: now.subtract(const Duration(minutes: 2)), via: Via.server, now: now, onMap: true),
                AgeTag(at: now.subtract(const Duration(minutes: 50)), via: Via.nearby, now: now, onMap: true),
                AgeTag(at: now.subtract(const Duration(hours: 3)), via: Via.nearby, now: now, onMap: true),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Kafle produktów w dwóch kolumnach; zaznaczona woda.
class _ProductGrid extends StatelessWidget {
  const _ProductGrid();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - SzSpace.s8) / 2;

        return Wrap(
          spacing: SzSpace.s8,
          runSpacing: SzSpace.s8,
          children: Product.values
              .map(
                (p) => SizedBox(
                  width: width,
                  child: ProductTile(product: p, selected: p == Product.water, caption: productUnit(p), onTap: () {}),
                ),
              )
              .toList(),
        );
      },
    );
  }
}

/// Pole tekstowe i przełączniki w motywie (stan niesie też kształt: znacznik w przełączniku).
class _Controls extends StatelessWidget {
  const _Controls();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TextField(
          decoration: InputDecoration(labelText: 'Notatka', hintText: 'Np. wejście od strony SOR'),
        ),
        const SizedBox(height: SzSpace.s12),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Woda'), value: true, onChanged: (_) {}),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Leki'), value: false, onChanged: (_) {}),
      ],
    );
  }
}

class _IconLabel extends StatelessWidget {
  const _IconLabel({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: SzSize.icon),
        const SizedBox(width: SzSpace.s8),
        Flexible(child: Text(label, style: SzText.body)),
      ],
    );
  }
}

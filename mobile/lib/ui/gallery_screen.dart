// WZORNIK: jeden ekran ze wszystkimi tokenami i komponentami we wszystkich wariantach.
// Uruchamiany przez --dart-define=GALLERY=true. Oglądany na bramce G0, zanim styl zostanie powielony.

import 'package:flutter/material.dart';

import '../contracts/models.dart';
import 'ui.dart';

class GalleryScreen extends StatelessWidget {
  const GalleryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    DateTime ago(Duration d) => now.subtract(d);

    return Scaffold(
      appBar: AppBar(title: const Text('Wzornik SZTAFETA')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: SzSpace.s48),
          children: [
            const SectionHeader('Kolory'),
            _padded(const _Swatches()),

            const SectionHeader('Typografia (Inter, cyfry tabelaryczne)'),
            _padded(const _TypeScale()),

            const SectionHeader('Pasek łączności'),
            _bar('Zwykły', SyncStatus(lastServerContact: ago(const Duration(minutes: 2)), peersInRange: 3, pendingOut: 4), now),
            _bar('Brak serwera', const SyncStatus(peersInRange: 1, pendingOut: 7), now),
            _bar('Serwer odcięty (demo)', SyncStatus(lastServerContact: ago(const Duration(minutes: 9)), serverCut: true, peersInRange: 2), now),
            _bar('Tryb samolotowy', const SyncStatus(airplaneMode: true, peersInRange: 2), now),
            _bar('Samolot, Bluetooth wyłączony', const SyncStatus(airplaneMode: true, bluetoothOn: false), now),
            _bar('Brak lokalizacji', SyncStatus(lastServerContact: ago(const Duration(minutes: 1)), locationOn: false), now),

            const SectionHeader('Przyciski akcji'),
            _padded(Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BigActionButton(label: 'Przyjmij', icon: Icons.check_outlined, onPressed: () {}),
                const SizedBox(height: SzSpace.s12),
                BigActionButton(
                  label: 'Odrzuć propozycję',
                  variant: BigActionVariant.secondary,
                  onPressed: () {},
                ),
                const SizedBox(height: SzSpace.s12),
                BigActionButton(
                  label: 'Zgłoś utrudnienie',
                  icon: Icons.report_outlined,
                  variant: BigActionVariant.danger,
                  onPressed: () {},
                ),
                const SizedBox(height: SzSpace.s12),
                const BigActionButton(label: 'Wyślij (nieaktywny)', onPressed: null),
              ],
            )),

            const SectionHeader('Wiek i źródło (AgeTag)'),
            _padded(Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _labeled('< 5 min', AgeTag(at: ago(const Duration(minutes: 2)), via: Via.server, now: now)),
                _labeled('5–30 min', AgeTag(at: ago(const Duration(minutes: 12)), via: Via.nearby, now: now)),
                _labeled('30 min – 2 h', AgeTag(at: ago(const Duration(minutes: 50)), via: Via.nearby, now: now)),
                _labeled('> 2 h', AgeTag(at: ago(const Duration(hours: 3)), via: Via.nearby, now: now)),
                _labeled('To urządzenie', AgeTag(at: ago(const Duration(seconds: 20)), via: Via.local, now: now)),
              ],
            )),

            const SectionHeader('Wiarygodność (CredibilityBar)'),
            _padded(const Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CredibilityBar(level: CredibilityLevel.unconfirmed, confirmations: 1),
                SizedBox(height: SzSpace.s12),
                CredibilityBar(level: CredibilityLevel.probable, confirmations: 3),
                SizedBox(height: SzSpace.s12),
                CredibilityBar(level: CredibilityLevel.confirmed, confirmations: 6),
              ],
            )),

            const SectionHeader('Pilność (UrgencyTag)'),
            _padded(Wrap(
              spacing: SzSpace.s24,
              runSpacing: SzSpace.s12,
              children: [for (final u in Urgency.values) UrgencyTag(urgency: u)],
            )),

            const SectionHeader('Dostępność (AvailabilityChip)'),
            _padded(Wrap(
              spacing: SzSpace.s8,
              runSpacing: SzSpace.s8,
              children: [
                for (final a in Availability.values) AvailabilityChip(availability: a),
                const AvailabilityChip(availability: null),
              ],
            )),

            const SectionHeader('Produkty (ProductTile)'),
            _padded(LayoutBuilder(builder: (context, c) {
              final w = (c.maxWidth - SzSpace.s8) / 2;
              return Wrap(
                spacing: SzSpace.s8,
                runSpacing: SzSpace.s8,
                children: [
                  for (final p in Product.values)
                    SizedBox(
                      width: w,
                      child: ProductTile(
                        product: p,
                        selected: p == Product.water,
                        caption: productUnit(p),
                        onTap: () {},
                      ),
                    ),
                ],
              );
            })),

            const SectionHeader('Rodzaje punktów i utrudnień'),
            _padded(Wrap(
              spacing: SzSpace.s16,
              runSpacing: SzSpace.s12,
              children: [
                for (final k in SiteKind.values) _iconLabel(siteKindIcon(k), siteKindLabel(k)),
                for (final k in ObstructionKind.values)
                  _iconLabel(obstructionKindIcon(k), obstructionKindLabel(k)),
              ],
            )),

            const SectionHeader('Odliczanie (Countdown)'),
            _padded(Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _labeled('Duży, zostało 1 h 25 min', Countdown(deadline: now.add(const Duration(minutes: 85, seconds: 9)), large: true, now: now)),
                _labeled('Poniżej 15 min', Countdown(deadline: now.add(const Duration(minutes: 9, seconds: 30)), now: now)),
                _labeled('Po terminie', Countdown(deadline: now.subtract(const Duration(minutes: 3, seconds: 12)), now: now)),
                _labeled('Na żywo (co sekundę)', Countdown(deadline: now.add(const Duration(hours: 2, minutes: 5)))),
              ],
            )),

            const SectionHeader('Nagłówek roli (RoleHeader)'),
            const RoleHeader(
              identity: Identity(
                role: Role.driver,
                name: 'K3 · Marek Wójcik',
                subjectId: 3,
                grantedBy: 'sztab',
                orgName: 'SpedPol',
              ),
            ),
            const RoleHeader(
              identity: Identity(role: Role.facility, name: 'Szpital Praski', subjectId: 1, grantedBy: 'sztab'),
            ),
            const RoleHeader(
              identity: Identity(role: Role.warehouse, name: 'Magazynier W1 Odolany', subjectId: 10, grantedBy: 'sztab'),
            ),
            const RoleHeader(identity: Identity.resident),

            const SectionHeader('Wiersze informacji (InfoRow)'),
            InfoRow(
              icon: Icons.place_outlined,
              label: 'Dokąd',
              value: 'Szpital Praski',
              footer: AgeTag(at: ago(const Duration(minutes: 4)), via: Via.server, now: now),
            ),
            const InfoRow(icon: Icons.call_outlined, label: 'Kontakt', value: 'dyżurny 22 555 01 01'),
            InfoRow(
              icon: Icons.inventory_2_outlined,
              label: 'Stan magazynu',
              value: 'Woda: 40 · dostępne 34',
              footer: AgeTag(at: ago(const Duration(hours: 3)), via: Via.local, now: now),
              onTap: () {},
            ),

            const SectionHeader('Przykład karty (powierzchnia)'),
            _padded(Surface(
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
                  AgeTag(at: ago(const Duration(minutes: 20)), via: Via.server, now: now),
                ],
              ),
            )),

            const SectionHeader('Potwierdzenie na pełnym ekranie'),
            _padded(Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 440,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: SzRadius.normalAll,
                      border: Border.all(color: SzColors.border),
                    ),
                    child: ClipRRect(
                      borderRadius: SzRadius.normalAll,
                      child: FullScreenConfirmation(
                        title: 'Zapisane',
                        detail: 'Wyślemy, gdy pojawi się łączność.',
                        onContinue: () {},
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: SzSpace.s12),
                Builder(
                  builder: (context) => BigActionButton(
                    label: 'Pokaż na całym ekranie',
                    variant: BigActionVariant.secondary,
                    onPressed: () => FullScreenConfirmation.show(
                      context,
                      title: 'Rola nadana przez sztab',
                      detail: 'Kierowca K3 · SpedPol',
                    ),
                  ),
                ),
              ],
            )),
          ],
        ),
      ),
    );
  }

  static Widget _padded(Widget child) =>
      Padding(padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16), child: child);

  static Widget _bar(String caption, SyncStatus status, DateTime now) => Padding(
        padding: const EdgeInsets.only(bottom: SzSpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(SzSpace.s16, 0, SzSpace.s16, SzSpace.s4),
              child: Text(caption, style: SzText.caption),
            ),
            ConnectivityBarView(status: status, now: now, onTap: () {}, onEnableBluetooth: () {}, onEnableLocation: () {}),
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

  static Widget _iconLabel(IconData icon, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: SzSize.icon),
          const SizedBox(width: SzSpace.s8),
          Flexible(child: Text(label, style: SzText.body)),
        ],
      );
}

class _Swatches extends StatelessWidget {
  const _Swatches();

  static const _items = <(String, Color)>[
    ('Tło', SzColors.background),
    ('Powierzchnia', SzColors.surface),
    ('Obramowanie', SzColors.border),
    ('Tekst', SzColors.text),
    ('Tekst drugorzędny', SzColors.textSecondary),
    ('Tekst przygaszony', SzColors.textDim),
    ('Akcent', SzColors.accent),
    ('Krytyczny', SzColors.critical),
    ('Ostrzeżenie', SzColors.warning),
    ('Pozytywny', SzColors.positive),
    ('Główny przycisk', SzColors.primaryButton),
  ];

  static String _hex(Color c) =>
      '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final (name, color) in _items)
          Padding(
            padding: const EdgeInsets.only(bottom: SzSpace.s8),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: SzRadius.smallAll,
                    border: Border.all(color: SzColors.textDim),
                  ),
                ),
                const SizedBox(width: SzSpace.s12),
                Expanded(child: Text(name, style: SzText.body)),
                const SizedBox(width: SzSpace.s8),
                Text(_hex(color), style: SzText.caption),
              ],
            ),
          ),
      ],
    );
  }
}

class _TypeScale extends StatelessWidget {
  const _TypeScale();

  @override
  Widget build(BuildContext context) {
    Widget row(String name, TextStyle style, String sample) => Padding(
          padding: const EdgeInsets.only(bottom: SzSpace.s12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: SzText.caption),
              Text(sample, style: style),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row('Display 36', SzText.display, '12:08:41'),
        row('Liczba kluczowa 28', SzText.number, '1 234 567'),
        row('Nagłówek 24', SzText.headline, 'Kolejka zadań'),
        row('Tytuł 20', SzText.title, 'Szpital Praski'),
        row('Treść 16', SzText.body, 'Dostarcz 6 palet wody do 14:30.'),
        row('Treść 16 pogrubiona', SzText.bodyStrong, 'Przyjmij'),
        row('Etykieta 14', SzText.label, 'Serwer: 2 min temu'),
        row('Opis 14', SzText.caption, 'Cyfry tabelaryczne: 111 000 / 888 000'),
      ],
    );
  }
}

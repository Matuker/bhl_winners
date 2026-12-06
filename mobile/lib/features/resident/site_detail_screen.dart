import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';
import 'resident_sites.dart';

/// Szczegóły punktu pomocy. Tylko odczyt; dane na żywo z `sitesProvider`.
/// Na górze stan punktu (największy), pod nim czego brakuje, notatka, kontakt i odległość.
class SiteDetailScreen extends ConsumerWidget {
  const SiteDetailScreen({super.key, required this.siteId});

  final int siteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final site = ref.watch(
      sitesProvider.select(
        (async) => async.value?.where((s) => s.id == siteId && s.kind != SiteKind.warehouse).firstOrNull,
      ),
    );
    final me = ref.watch(myPositionProvider).value;

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InnerScreenHeader(
              title: site?.name ?? 'Punkt pomocy',
              subtitle: site == null ? null : siteKindLabel(site.kind),
            ),
            Expanded(
              child: site == null
                  ? const Padding(
                      padding: EdgeInsets.all(SzSpace.s16),
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: StateNotice(
                          icon: Icons.location_off_outlined,
                          text: 'Ten punkt nie jest już na liście.',
                        ),
                      ),
                    )
                  : _Body(site: site, distanceM: effectiveDistance(site, me)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Treść szczegółów: karta stanu i karta faktów o punkcie.
class _Body extends StatelessWidget {
  const _Body({required this.site, required this.distanceM});

  final SiteVM site;
  final double? distanceM;

  @override
  Widget build(BuildContext context) {
    final lacking = site.lacking.isEmpty
        ? (site.avail == null ? 'Brak danych' : 'Nic nie zgłoszono')
        : site.lacking.map(productLabel).join(', ');
    final distance = switch (distanceM) {
      final double meters => formatDistance(meters),
      null => 'Nieznana (brak pozycji telefonu)',
    };

    return ListView(
      padding: const EdgeInsets.all(SzSpace.s16),
      children: [
        _StateCard(site: site),
        const SizedBox(height: SzSpace.s12),
        Surface(
          padding: const EdgeInsets.symmetric(vertical: SzSpace.s4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (site.freePlaces case final places?)
                InfoRow(label: 'Wolne miejsca', icon: Icons.event_seat_outlined, value: '$places'),
              InfoRow(label: 'Czego brakuje', icon: Icons.inventory_2_outlined, value: lacking),
              InfoRow(
                label: 'Notatka',
                icon: Icons.notes_outlined,
                value: site.note.isEmpty ? 'Brak notatki' : site.note,
              ),
              InfoRow(
                label: 'Kontakt',
                icon: Icons.phone_outlined,
                value: site.contact.isEmpty ? 'Brak kontaktu' : site.contact,
              ),
              InfoRow(label: 'Odległość', icon: Icons.near_me_outlined, value: distance),
            ],
          ),
        ),
      ],
    );
  }
}

/// Stan punktu: ikona i słowo w kolorze stanu (największy element ekranu), wiek i źródło informacji.
class _StateCard extends StatelessWidget {
  const _StateCard({required this.site});

  final SiteVM site;

  @override
  Widget build(BuildContext context) {
    final info = site.info;
    final color = availabilityColor(site.avail);

    return Surface(
      tone: SurfaceTone.raised,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(availabilityIcon(site.avail), size: SzSize.iconLarge, color: color),
              const SizedBox(width: SzSpace.s12),
              Expanded(
                child: Text(availabilityLabel(site.avail), style: SzText.headline.copyWith(color: color)),
              ),
            ],
          ),
          const SizedBox(height: SzSpace.s12),
          if (info != null) ...[
            AgeTag.fromInfo(info),
            const SizedBox(height: SzSpace.s4),
            Text('Źródło: ${info.authorLabel}', style: SzText.caption),
          ] else
            const Text('Brak informacji o stanie', style: SzText.caption),
        ],
      ),
    );
  }
}

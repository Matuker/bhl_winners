import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';
import 'resident_sites.dart';

/// Szczegóły punktu pomocy. Tylko odczyt; dane na żywo z `sitesProvider`.
class SiteDetailScreen extends ConsumerWidget {
  const SiteDetailScreen({super.key, required this.siteId});

  final int siteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sites = ref.watch(sitesProvider).value ?? const <SiteVM>[];
    final me = ref.watch(myPositionProvider).value;
    SiteVM? site;
    for (final s in sites) {
      if (s.id == siteId && s.kind != SiteKind.warehouse) site = s;
    }

    return Scaffold(
      appBar: AppBar(title: Text(site?.name ?? 'Punkt pomocy')),
      body: site == null
          ? const Padding(
              padding: EdgeInsets.all(SzSpace.s24),
              child: Text('Ten punkt nie jest już na liście.', style: SzText.body),
            )
          : _Body(site: site, distanceM: effectiveDistance(site, me)),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.site, required this.distanceM});

  final SiteVM site;
  final double? distanceM;

  @override
  Widget build(BuildContext context) {
    final info = site.info;
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: SzSpace.s16),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(siteKindLabel(site.kind), style: SzText.caption),
              const SizedBox(height: SzSpace.s8),
              AvailabilityChip(availability: site.avail),
              const SizedBox(height: SzSpace.s8),
              if (info != null)
                AgeTag.fromInfo(info)
              else
                const Text('Brak informacji o stanie', style: SzText.caption),
            ],
          ),
        ),
        const SizedBox(height: SzSpace.s16),
        if (site.freePlaces != null)
          InfoRow(
            label: 'Wolne miejsca',
            icon: Icons.event_seat_outlined,
            value: '${site.freePlaces}',
          ),
        InfoRow(
          label: 'Czego brakuje',
          icon: Icons.inventory_2_outlined,
          value: site.lacking.isEmpty
              ? (site.avail == null ? 'Brak danych' : 'Nic nie zgłoszono')
              : site.lacking.map(productLabel).join(', '),
        ),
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
        InfoRow(
          label: 'Odległość',
          icon: Icons.near_me_outlined,
          value: distanceM == null ? 'Nieznana (brak pozycji telefonu)' : formatDistance(distanceM!),
        ),
        InfoRow(
          label: 'Źródło informacji',
          icon: Icons.verified_outlined,
          value: info == null ? 'Brak' : '${info.authorLabel} · ${viaLabel(info.via)}',
          footer: info == null ? null : AgeTag.fromInfo(info),
        ),
      ],
    );
  }
}

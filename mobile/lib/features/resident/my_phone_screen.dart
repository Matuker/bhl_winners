import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';
import '../connectivity/rejection_labels.dart';

/// „Twój telefon pomaga”: co ten telefon robi dla sieci. Tylko odczyt.
class MyPhoneScreen extends ConsumerWidget {
  const MyPhoneScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(syncStatusProvider).value ?? const SyncStatus();
    final rejected = s.rejected.entries.where((e) => e.value > 0).toList();
    final total = rejectedTotal(s.rejected);

    return ListView(
      padding: const EdgeInsets.only(bottom: SzSpace.s24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(SzSpace.s16, SzSpace.s16, SzSpace.s16, SzSpace.s8),
          child: Semantics(header: true, child: const Text('Twój telefon pomaga', style: SzText.title)),
        ),
        Padding(
          padding: const EdgeInsets.all(SzSpace.s16),
          child: Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${s.relayedCount}', style: SzText.display),
                const SizedBox(height: SzSpace.s4),
                Text(
                  'przekazanych ${plural(s.relayedCount, 'komunikat', 'komunikaty', 'komunikatów')} od innych',
                  style: SzText.body,
                ),
              ],
            ),
          ),
        ),
        InfoRow(
          label: 'Urządzenia w pobliżu',
          icon: Icons.devices_outlined,
          value: '${s.peersInRange}',
        ),
        InfoRow(
          label: 'Tryb energii',
          icon: Icons.battery_charging_full_outlined,
          value: syncModeLabel(s.mode),
        ),
        InfoRow(
          label: 'Odrzucone fałszywki',
          icon: Icons.gpp_bad_outlined,
          value: total == 0
              ? 'Brak'
              : '$total (${rejected.map((e) => '${rejectionLabel(e.key)}: ${e.value}').join(', ')})',
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(SzSpace.s16, SzSpace.s16, SzSpace.s16, 0),
          child: Text(
            'Telefon przenosi podpisane komunikaty od sztabu do ludzi w pobliżu, także bez internetu. '
            'Nie ujawnia Twojej tożsamości ani lokalizacji.',
            style: SzText.body,
          ),
        ),
      ],
    );
  }
}

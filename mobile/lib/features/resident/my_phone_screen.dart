import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';
import '../connectivity/rejection_labels.dart';

/// „Twój telefon pomaga”: co ten telefon robi dla sieci. Tylko odczyt.
/// Dominuje liczba przekazanych komunikatów; pod nią urządzenia w pobliżu, tryb energii
/// i odrzucone fałszywki według przyczyny.
class MyPhoneScreen extends ConsumerWidget {
  const MyPhoneScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(syncStatusProvider).value ?? const SyncStatus();

    return ListView(
      padding: const EdgeInsets.fromLTRB(SzSpace.s16, SzSpace.s16, SzSpace.s16, SzSpace.s24),
      children: [
        Semantics(header: true, child: const Text('Twój telefon pomaga', style: SzText.title)),
        const SizedBox(height: SzSpace.s16),
        _RelayedCard(count: status.relayedCount),
        const SizedBox(height: SzSpace.s8),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _StatTile(
                  icon: Icons.devices_outlined,
                  label: 'Urządzenia w pobliżu',
                  value: '${status.peersInRange}',
                ),
              ),
              const SizedBox(width: SzSpace.s8),
              Expanded(
                child: _StatTile(
                  icon: Icons.battery_charging_full_outlined,
                  label: 'Tryb energii',
                  value: syncModeLabel(status.mode),
                ),
              ),
            ],
          ),
        ),
        const SectionHeader('Odrzucone fałszywki'),
        _RejectedList(rejected: status.rejected),
        const SizedBox(height: SzSpace.s24),
        Text(
          'Telefon przenosi podpisane komunikaty od sztabu do ludzi w pobliżu, także bez internetu. '
          'Nie ujawnia Twojej tożsamości ani lokalizacji.',
          style: SzText.body.copyWith(color: SzColors.textSecondary),
        ),
      ],
    );
  }
}

/// Liczba przekazanych cudzych komunikatów: liczba kluczowa ekranu (40 sp) i podpis.
class _RelayedCard extends StatelessWidget {
  const _RelayedCard({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Surface(
      tone: SurfaceTone.raised,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$count', style: SzText.display),
                const SizedBox(height: SzSpace.s4),
                Text(
                  'przekazanych ${plural(count, 'komunikat', 'komunikaty', 'komunikatów')} od innych',
                  style: SzText.body,
                ),
              ],
            ),
          ),
          const SizedBox(width: SzSpace.s12),
          // Akcent: dane w ruchu (komunikaty przekazywane dalej przez ten telefon).
          const Icon(Icons.hub_outlined, size: SzSize.iconLarge, color: SzColors.accent),
        ],
      ),
    );
  }
}

/// Mała karta „etykieta + wartość” w parze obok drugiej.
class _StatTile extends StatelessWidget {
  const _StatTile({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: SzSize.iconSmall, color: SzColors.textSecondary),
          const SizedBox(height: SzSpace.s8),
          Text(label, style: SzText.caption),
          const SizedBox(height: SzSpace.s4),
          Text(value, style: SzText.title),
        ],
      ),
    );
  }
}

/// Odrzucone komunikaty: lista przyczyn z liczbami, najczęstsza pierwsza; bez odrzuceń jedno zdanie.
class _RejectedList extends StatelessWidget {
  const _RejectedList({required this.rejected});

  /// Przyczyna (kod z rdzenia albo etykieta) → liczba.
  final Map<String, int> rejected;

  @override
  Widget build(BuildContext context) {
    final reasons = rejected.entries.where((entry) => entry.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    if (reasons.isEmpty) {
      return const StateNotice(
        icon: Icons.verified_user_outlined,
        text: 'Brak. Każdy odebrany komunikat miał ważny podpis.',
        color: SzColors.positive,
      );
    }

    return Surface(
      padding: const EdgeInsets.symmetric(vertical: SzSpace.s4),
      child: Column(
        children: reasons.map((entry) => _RejectionRow(reason: rejectionLabel(entry.key), count: entry.value)).toList(),
      ),
    );
  }
}

/// Jedna przyczyna odrzucenia: ikona tarczy, etykieta i liczba po prawej.
class _RejectionRow extends StatelessWidget {
  const _RejectionRow({required this.reason, required this.count});

  final String reason;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16, vertical: SzSpace.s12),
      child: Row(
        children: [
          const Icon(Icons.gpp_bad_outlined, size: SzSize.icon, color: SzColors.critical),
          const SizedBox(width: SzSpace.s12),
          Expanded(child: Text(reason, style: SzText.body)),
          const SizedBox(width: SzSpace.s12),
          Text('$count', style: SzText.title),
        ],
      ),
    );
  }
}

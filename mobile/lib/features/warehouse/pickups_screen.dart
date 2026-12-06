import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';

/// Do wydania (07 §6): zlecenia z tego magazynu. Tylko podgląd; odbiór potwierdza kierowca.
class PickupsScreen extends ConsumerWidget {
  const PickupsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pickups = ref.watch(pickupsProvider).value ?? const <PickupVM>[];

    return ListView(
      padding: const EdgeInsets.all(SzSpace.s16),
      children: [
        const Text('Do wydania', style: SzText.headline),
        const SizedBox(height: SzSpace.s4),
        const Text('Odbiór potwierdza kierowca.', style: SzText.caption),
        const SizedBox(height: SzSpace.s16),
        if (pickups.isEmpty)
          const StateNotice(icon: Icons.inbox_outlined, text: 'Nic do wydania. Nowe zlecenia pojawią się tutaj.')
        else
          ...pickups.map(
            (p) => Padding(
              padding: const EdgeInsets.only(bottom: SzSpace.s8),
              child: _PickupCard(pickup: p),
            ),
          ),
      ],
    );
  }
}

/// Karta zlecenia: produkt, ilość jako liczba kluczowa, pojazd i cel, stan (ikona i słowo) z wiekiem informacji.
class _PickupCard extends StatelessWidget {
  const _PickupCard({required this.pickup});

  final PickupVM pickup;

  static IconData _getStateIcon(PickupState s) => switch (s) {
    PickupState.reserved => Icons.lock_clock_outlined,
    PickupState.enRoute => Icons.local_shipping_outlined,
    PickupState.pickedUp => Icons.check_circle_outline,
  };

  /// Kolor ikony stanu: w drodze to ruch (akcent), odebrane to sukces, zarezerwowane neutralnie.
  static Color _getStateColor(PickupState s) => switch (s) {
    PickupState.reserved => SzColors.textSecondary,
    PickupState.enRoute => SzColors.accent,
    PickupState.pickedUp => SzColors.positive,
  };

  @override
  Widget build(BuildContext context) {
    final unit = productUnit(pickup.product);

    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(productIcon(pickup.product), size: SzSize.icon, color: SzColors.textSecondary),
              const SizedBox(width: SzSpace.s12),
              Expanded(child: Text(productLabel(pickup.product), style: SzText.title)),
            ],
          ),
          const SizedBox(height: SzSpace.s8),
          Semantics(
            label: '${pickup.qty} × $unit',
            excludeSemantics: true,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: '${pickup.qty}', style: SzText.number),
                  TextSpan(
                    text: ' × $unit',
                    style: SzText.body.copyWith(color: SzColors.textSecondary),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: SzSpace.s12),
          _Fact(label: 'Pojazd', value: pickup.vehicleName),
          const SizedBox(height: SzSpace.s4),
          _Fact(label: 'Cel', value: pickup.to.name),
          const SizedBox(height: SzSpace.s12),
          Row(
            children: [
              Icon(_getStateIcon(pickup.state), size: SzSize.iconSmall, color: _getStateColor(pickup.state)),
              const SizedBox(width: SzSpace.s8),
              Expanded(child: Text(pickupStateLabel(pickup.state), style: SzText.bodyStrong)),
            ],
          ),
          const SizedBox(height: SzSpace.s4),
          AgeTag.fromInfo(pickup.info),
        ],
      ),
    );
  }
}

/// Fakt zlecenia: etykieta przygaszona, wartość zwykłym tekstem, np. „Pojazd  K3”.
class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$label: ', style: SzText.label),
          TextSpan(text: value, style: SzText.body),
        ],
      ),
    );
  }
}

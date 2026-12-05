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
          const Text('Nic do wydania. Nowe zlecenia pojawią się tutaj.', style: SzText.body)
        else
          for (final p in pickups) ...[_PickupCard(pickup: p), const SizedBox(height: SzSpace.s8)],
      ],
    );
  }
}

IconData _stateIcon(PickupState s) => switch (s) {
      PickupState.reserved => Icons.lock_clock_outlined,
      PickupState.enRoute => Icons.local_shipping_outlined,
      PickupState.pickedUp => Icons.check_circle_outline,
    };

class _PickupCard extends StatelessWidget {
  const _PickupCard({required this.pickup});
  final PickupVM pickup;

  @override
  Widget build(BuildContext context) {
    final done = pickup.state == PickupState.pickedUp;
    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(productIcon(pickup.product), size: SzSize.icon),
              const SizedBox(width: SzSpace.s12),
              Expanded(child: Text(productLabel(pickup.product), style: SzText.title)),
            ],
          ),
          Text('${pickup.qty} × ${productUnit(pickup.product)}', style: SzText.body),
          const SizedBox(height: SzSpace.s8),
          Text('Pojazd: ${pickup.vehicleName}', style: SzText.body),
          Text('Cel: ${pickup.to.name}', style: SzText.body),
          const SizedBox(height: SzSpace.s8),
          Row(
            children: [
              Icon(_stateIcon(pickup.state), size: 20, color: done ? SzColors.positive : SzColors.text),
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

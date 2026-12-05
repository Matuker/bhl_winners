import 'package:flutter/material.dart';

import '../contracts/models.dart';
import 'labels.dart';
import 'tokens.dart';

/// Dostępność punktu: ikona + słowo; `null` = brak informacji.
class AvailabilityChip extends StatelessWidget {
  const AvailabilityChip({super.key, required this.availability});

  final Availability? availability;

  @override
  Widget build(BuildContext context) {
    final color = availabilityColor(availability);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: SzRadius.smallAll,
        border: Border.all(color: color, width: SzSize.border),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: SzSpace.s12, vertical: SzSpace.s4 + 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(availabilityIcon(availability), size: 18, color: color),
            const SizedBox(width: SzSpace.s8),
            Flexible(
              child: Text(
                availabilityLabel(availability),
                style: SzText.label.copyWith(color: color, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

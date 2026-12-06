import 'package:flutter/material.dart';

import '../contracts/models.dart';
import 'labels.dart';
import 'tokens.dart';

/// Dostępność punktu: ikona + słowo w kolorze stanu, bez ramki; `null` = brak informacji.
class AvailabilityChip extends StatelessWidget {
  const AvailabilityChip({super.key, required this.availability});

  final Availability? availability;

  @override
  Widget build(BuildContext context) {
    final color = availabilityColor(availability);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(availabilityIcon(availability), size: SzSize.iconSmall, color: color),
        const SizedBox(width: SzSpace.s4),
        Flexible(
          child: Text(availabilityLabel(availability), style: SzText.labelStrong.copyWith(color: color)),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../contracts/models.dart';
import 'labels.dart';
import 'tokens.dart';

/// Pilność: zawsze ikona + słowo, bez ramki; kolor tylko dla krytycznej i wysokiej.
class UrgencyTag extends StatelessWidget {
  const UrgencyTag({super.key, required this.urgency});

  final Urgency urgency;

  @override
  Widget build(BuildContext context) {
    final color = urgencyColor(urgency);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(urgencyIcon(urgency), size: SzSize.iconSmall, color: color),
        const SizedBox(width: SzSpace.s4),
        Flexible(
          child: Text(urgencyLabel(urgency), style: SzText.labelStrong.copyWith(color: color)),
        ),
      ],
    );
  }
}

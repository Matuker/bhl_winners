import 'package:flutter/material.dart';

import '../contracts/models.dart';
import 'labels.dart';
import 'tokens.dart';

/// Pilność: zawsze ikona + słowo; kolor tylko dla krytycznej i wysokiej.
class UrgencyTag extends StatelessWidget {
  const UrgencyTag({super.key, required this.urgency});

  final Urgency urgency;

  @override
  Widget build(BuildContext context) {
    final color = urgencyColor(urgency);
    final strong = urgency == Urgency.critical || urgency == Urgency.high;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(urgencyIcon(urgency), size: 18, color: color),
        const SizedBox(width: SzSpace.s4 + 2),
        Flexible(
          child: Text(
            urgencyLabel(urgency),
            style: (strong ? SzText.bodyStrong : SzText.body).copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

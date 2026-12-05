import 'package:flutter/material.dart';

import '../contracts/models.dart';
import 'labels.dart';
import 'tokens.dart';

/// Wiarygodność: trzy segmenty + słowo + liczba zgłaszających.
class CredibilityBar extends StatelessWidget {
  const CredibilityBar({super.key, required this.level, required this.confirmations});

  final CredibilityLevel level;
  final int confirmations;

  @override
  Widget build(BuildContext context) {
    final filled = credibilitySegments(level);
    final word = credibilityLabel(level);
    final count = '$confirmations ${plural(confirmations, 'zgłoszenie', 'zgłoszenia', 'zgłoszeń')}';

    return Semantics(
      label: 'Wiarygodność: $word, $count',
      excludeSemantics: true,
      child: Row(
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: SzSpace.s4),
            Container(
              width: 20,
              height: 8,
              decoration: BoxDecoration(
                color: i < filled ? SzColors.text : Colors.transparent,
                borderRadius: BorderRadius.circular(2),
                border: Border.all(color: i < filled ? SzColors.text : SzColors.textDim),
              ),
            ),
          ],
          const SizedBox(width: SzSpace.s12),
          Expanded(
            child: Text('$word · $count', style: SzText.label.copyWith(color: SzColors.text)),
          ),
        ],
      ),
    );
  }
}

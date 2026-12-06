import 'package:flutter/material.dart';

import '../contracts/models.dart';
import 'labels.dart';
import 'tokens.dart';

/// Wiarygodność: trzy segmenty + słowo + liczba zgłaszających.
class CredibilityBar extends StatelessWidget {
  const CredibilityBar({super.key, required this.level, required this.confirmations});

  final CredibilityLevel level;
  final int confirmations;

  static const int _segments = 3;
  static const double _segmentWidth = 20;
  static const double _segmentHeight = 8;
  static const Radius _segmentCorner = Radius.circular(2);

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
          for (var i = 0; i < _segments; i++) ...[
            if (i > 0) const SizedBox(width: SzSpace.s4),
            Container(
              width: _segmentWidth,
              height: _segmentHeight,
              decoration: BoxDecoration(
                color: i < filled ? SzColors.text : Colors.transparent,
                borderRadius: const BorderRadius.all(_segmentCorner),
                border: Border.all(color: i < filled ? SzColors.text : SzColors.textDim, width: SzSize.border),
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

import 'package:flutter/material.dart';

import 'tokens.dart';

/// Płaska powierzchnia: obramowanie 1 px, promień 8, bez cienia.
class Surface extends StatelessWidget {
  const Surface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(SzSpace.s16),
    this.borderColor = SzColors.border,
    this.color = SzColors.surface,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color borderColor;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: SzRadius.normalAll,
        border: Border.all(color: borderColor, width: SzSize.border),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

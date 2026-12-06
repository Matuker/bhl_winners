import 'package:flutter/material.dart';

import 'tokens.dart';

/// Poziom powierzchni: hierarchię niesie odcień, nie ramka.
enum SurfaceTone {
  /// Karta na tle ekranu.
  base,

  /// Element wyróżniony albo leżący nad kartą (baner decyzji, płytka).
  raised,
}

/// Płaska powierzchnia: promień 8, bez cienia. Poziom wyznacza odcień ([tone]).
/// Ramka 1 px tylko na życzenie ([borderColor]): element interaktywny, zaznaczony albo stan.
class Surface extends StatelessWidget {
  const Surface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(SzSpace.s16),
    this.tone = SurfaceTone.base,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final SurfaceTone tone;

  /// Brak = bez ramki.
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final borderColor = this.borderColor;
    final color = switch (tone) {
      SurfaceTone.base => SzColors.surface,
      SurfaceTone.raised => SzColors.surfaceRaised,
    };

    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: SzRadius.normalAll,
        border: borderColor == null ? null : Border.all(color: borderColor, width: SzSize.border),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

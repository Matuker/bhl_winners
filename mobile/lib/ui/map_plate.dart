import 'package:flutter/material.dart';

import 'tokens.dart';

/// Nieprzezroczysta płytka nad mapą (podsumowanie trasy, przełącznik, filtry, liczba utrudnień):
/// odcień raised i ramka 1 px. Bez szkła i rozmycia (spec 07 §5).
class MapPlate extends StatelessWidget {
  const MapPlate({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: SzSpace.s12, vertical: SzSpace.s8),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SzColors.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: SzRadius.normalAll,
        side: const BorderSide(color: SzColors.border, width: SzSize.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    );
  }
}

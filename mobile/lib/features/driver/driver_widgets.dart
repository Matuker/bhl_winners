// Pomocnicze funkcje i widżety ekranów kierowcy. Baner decyzji, przyciski wyboru i komunikat stanu
// są we wspólnej warstwie (ui/decision_banner.dart); eksport poniżej zachowuje dotychczasowe importy.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../contracts/models.dart';
import '../../ui/ui.dart';

export '../../ui/decision_banner.dart' show ChoiceButton, ChoiceRow, DecisionBanner, StateNotice;

/// Odległość w metrach między dwoma punktami (haversine).
double distanceMeters(GeoPoint a, GeoPoint b) {
  const r = 6371000.0;
  const toRad = math.pi / 180;
  final dLat = (b.lat - a.lat) * toRad;
  final dLon = (b.lon - a.lon) * toRad;
  final h =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(a.lat * toRad) * math.cos(b.lat * toRad) * math.pow(math.sin(dLon / 2), 2);

  return 2 * r * math.asin(math.sqrt(h.toDouble()));
}

String orderCode(int orderId) => 'Z-$orderId';

String formatDistance(int meters) {
  if (meters < 1000) return '$meters m';

  return '${(meters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
}

String formatDuration(int seconds) {
  final min = (seconds / 60).round();
  if (min < 60) return '$min min';

  return '${min ~/ 60} h ${(min % 60).toString().padLeft(2, '0')} min';
}

/// Czas widoczności krótkiego komunikatu po akcji.
const Duration driverToastDuration = Duration(milliseconds: 1500);

/// Krótki komunikat po akcji. Znika po [driverToastDuration] i nie blokuje ekranu; wygląd z motywu
/// (`snackBarTheme`).
void showDriverToast(BuildContext context, String text) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;

  messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text), duration: driverToastDuration));
}

/// Pas przypięty do dołu ekranu kierowcy (akcje kolejki, decyzja na mapie): tło ekranu, linia
/// u góry i odstęp 16 dp. Nieprzezroczysty, więc nad mapą treść jest czytelna bez szkła i rozmycia.
class DriverDock extends StatelessWidget {
  const DriverDock({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: SzColors.background,
        border: Border(
          top: BorderSide(color: SzColors.border, width: SzSize.border),
        ),
      ),
      child: Padding(padding: const EdgeInsets.all(SzSpace.s16), child: child),
    );
  }
}

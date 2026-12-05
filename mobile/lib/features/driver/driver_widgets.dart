// Widżety lokalne ekranów kierowcy. Brakujące we wspólnej warstwie ui/ (zgłoszone w raporcie):
// przycisk decyzji obok siebie (min. 56 dp), baner z decyzją, komunikat stanu, krótki komunikat.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../contracts/models.dart';
import '../../ui/ui.dart';

/// Odległość w metrach między dwoma punktami (haversine).
double distanceMeters(GeoPoint a, GeoPoint b) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(b.lat - a.lat);
  final dLon = rad(b.lon - a.lon);
  final h = math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(a.lat)) * math.cos(rad(b.lat)) * math.pow(math.sin(dLon / 2), 2);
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

/// Krótki komunikat po akcji. Znika po 1,5 s i nie blokuje ekranu.
void showDriverToast(BuildContext context, String text) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(text, style: SzText.bodyStrong),
        duration: const Duration(milliseconds: 1500),
        backgroundColor: SzColors.surface,
        elevation: 0,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: SzRadius.normalAll,
          side: const BorderSide(color: SzColors.border, width: SzSize.border),
        ),
      ),
    );
}

/// Przycisk decyzji do ustawienia obok siebie: min. 56 dp, tekst zawija się zamiast się ucinać.
class ChoiceButton extends StatelessWidget {
  const ChoiceButton({super.key, required this.label, required this.onPressed, this.emphasized = false});

  final String label;
  final VoidCallback onPressed;

  /// Wybór domyślny: obramowanie w kolorze akcentu.
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: SzSize.touch),
        child: Material(
          color: SzColors.background,
          shape: RoundedRectangleBorder(
            borderRadius: SzRadius.normalAll,
            side: BorderSide(color: emphasized ? SzColors.accent : SzColors.border, width: SzSize.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: SzSpace.s8, vertical: SzSpace.s12),
              child: Center(
                child: Text(label, textAlign: TextAlign.center, style: SzText.bodyStrong),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dwa przyciski decyzji w jednym rzędzie.
class ChoiceRow extends StatelessWidget {
  const ChoiceRow({
    super.key,
    required this.positiveLabel,
    required this.onPositive,
    required this.negativeLabel,
    required this.onNegative,
  });

  final String positiveLabel;
  final VoidCallback onPositive;
  final String negativeLabel;
  final VoidCallback onNegative;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: ChoiceButton(label: positiveLabel, onPressed: onPositive, emphasized: true)),
          const SizedBox(width: SzSpace.s8),
          Expanded(child: ChoiceButton(label: negativeLabel, onPressed: onNegative)),
        ],
      ),
    );
  }
}

/// Baner z decyzją: tytuł, opis, wiek i źródło, dwa przyciski.
class DecisionBanner extends StatelessWidget {
  const DecisionBanner({
    super.key,
    required this.icon,
    required this.title,
    this.detail = '',
    this.info,
    required this.positiveLabel,
    required this.onPositive,
    required this.negativeLabel,
    required this.onNegative,
  });

  final IconData icon;
  final String title;
  final String detail;
  final InfoVM? info;
  final String positiveLabel;
  final VoidCallback onPositive;
  final String negativeLabel;
  final VoidCallback onNegative;

  @override
  Widget build(BuildContext context) {
    return Surface(
      borderColor: SzColors.accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: SzSize.icon, color: SzColors.accent),
              const SizedBox(width: SzSpace.s12),
              Expanded(child: Text(title, style: SzText.bodyStrong)),
            ],
          ),
          if (detail.isNotEmpty) ...[
            const SizedBox(height: SzSpace.s8),
            Text(detail, style: SzText.body.copyWith(color: SzColors.textSecondary)),
          ],
          if (info != null) ...[const SizedBox(height: SzSpace.s8), AgeTag.fromInfo(info!)],
          const SizedBox(height: SzSpace.s16),
          ChoiceRow(
            positiveLabel: positiveLabel,
            onPositive: onPositive,
            negativeLabel: negativeLabel,
            onNegative: onNegative,
          ),
        ],
      ),
    );
  }
}

/// Komunikat stanu (pusta kolejka, brak GPS, brak trasy): ikona i tekst, bez ozdób.
class StateNotice extends StatelessWidget {
  const StateNotice({super.key, required this.icon, required this.text, this.color = SzColors.textSecondary});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Surface(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: SzSize.icon, color: color),
          const SizedBox(width: SzSpace.s12),
          Expanded(child: Text(text, style: SzText.body)),
        ],
      ),
    );
  }
}

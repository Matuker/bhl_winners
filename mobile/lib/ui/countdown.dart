import 'dart:async';

import 'package:flutter/material.dart';

import 'tokens.dart';

/// Odliczanie do terminu, odświeżane co sekundę, cyfry o stałej szerokości.
/// < 15 min: bursztynowe; po terminie: czerwone z dopiskiem „po terminie”.
/// Kolor przechodzi płynnie przy progach. Zawsze z ikoną i tekstem (kolor nie jest jedynym nośnikiem).
class Countdown extends StatefulWidget {
  const Countdown({super.key, required this.deadline, this.large = false, this.extraLarge = false, this.now});

  final DateTime deadline;

  /// Duża liczba kluczowa (28 sp).
  final bool large;

  /// Główne odliczanie ekranu (36 sp, [SzText.numberLarge]); ma pierwszeństwo przed [large].
  final bool extraLarge;

  /// Stały „teraz” (testy, wzornik). Domyślnie zegar systemowy, odświeżany co 1 s.
  final DateTime? now;

  /// „1:23:45”, „04:09”; po terminie bez znaku (znaczenie niesie dopisek).
  static String format(Duration remaining) {
    final d = remaining.isNegative ? -remaining : remaining;
    final h = d.inHours;
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');

    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  State<Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<Countdown> {
  Timer? _timer;

  /// Próg „wkrótce”: poniżej tego czasu odliczanie jest bursztynowe.
  static const Duration _soon = Duration(minutes: 15);

  /// Dopisek „po terminie” w rozmiarze etykiety; kolor dziedziczy z animowanego stylu.
  static final TextStyle _overdueStyle = TextStyle(
    fontSize: SzText.label.fontSize,
    fontWeight: SzText.label.fontWeight,
  );

  @override
  void initState() {
    super.initState();
    if (widget.now == null) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remaining = widget.deadline.difference(widget.now ?? DateTime.now());
    final overdue = remaining.isNegative;
    final soon = !overdue && remaining < _soon;

    final (Color color, IconData icon) = overdue
        ? (SzColors.critical, Icons.error_outline)
        : soon
        ? (SzColors.warning, Icons.hourglass_bottom_outlined)
        : (SzColors.text, Icons.timer_outlined);
    final base = widget.extraLarge
        ? SzText.numberLarge
        : widget.large
        ? SzText.number
        : SzText.bodyStrong;
    final iconSize = widget.large || widget.extraLarge ? SzSize.iconLarge : SzSize.iconSmall;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: iconSize, color: color),
        const SizedBox(width: SzSpace.s8),
        Flexible(
          child: AnimatedDefaultTextStyle(
            style: base.copyWith(color: color),
            duration: SzMotion.normal,
            curve: SzMotion.enter,
            child: Text.rich(
              TextSpan(
                children: [
                  if (overdue) TextSpan(text: 'po terminie ', style: _overdueStyle),
                  TextSpan(text: Countdown.format(remaining)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

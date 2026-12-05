import 'dart:async';

import 'package:flutter/material.dart';

import 'tokens.dart';

/// Odliczanie do terminu, odświeżane co sekundę, cyfry o stałej szerokości.
/// < 15 min: bursztynowe; po terminie: czerwone z dopiskiem „po terminie”.
/// Zawsze z ikoną i tekstem (kolor nie jest jedynym nośnikiem).
class Countdown extends StatefulWidget {
  const Countdown({super.key, required this.deadline, this.large = false, this.now});

  final DateTime deadline;

  /// Duża liczba kluczowa (28 sp).
  final bool large;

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
    final soon = !overdue && remaining < const Duration(minutes: 15);

    final color = overdue
        ? SzColors.critical
        : soon
            ? SzColors.warning
            : SzColors.text;
    final icon = overdue
        ? Icons.error_outline
        : soon
            ? Icons.hourglass_bottom_outlined
            : Icons.timer_outlined;
    final base = widget.large ? SzText.number : SzText.bodyStrong;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: widget.large ? 28 : 20, color: color),
        const SizedBox(width: SzSpace.s8),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                if (overdue) TextSpan(text: 'po terminie ', style: SzText.label.copyWith(color: color)),
                TextSpan(text: Countdown.format(remaining), style: base.copyWith(color: color)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

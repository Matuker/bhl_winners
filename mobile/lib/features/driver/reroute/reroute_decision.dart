// Propozycja objazdu u kierowcy (spec 06 §5, 07 §6): baner z jedną decyzją, dwa duże przyciski.
// Trasa zmienia się dopiero po dotknięciu; bez odpowiedzi kierowca jedzie dotychczasową trasą.

import 'package:flutter/material.dart';

import '../../../contracts/models.dart';
import '../../../ui/ui.dart';
import '../driver_widgets.dart';

class RerouteDecision extends StatelessWidget {
  const RerouteDecision({super.key, required this.reroute, required this.onAnswer, this.now});

  final RerouteVM reroute;

  /// `true` = „Jadę objazdem”, `false` = „Zostaję”.
  final void Function(bool accept) onAnswer;

  /// Zegar do liczenia wieku zgłoszenia (testy); domyślnie bieżący czas.
  final DateTime? now;

  /// Treść szczegółów: co omija, kto zgłosił, jak wiarygodne, jak dawno.
  static String detailText(RerouteVM reroute, DateTime now) {
    final o = reroute.obstruction;
    final age = formatAge(now.difference(o.info.at));
    return 'Omija: ${reroute.avoids}. '
        'Zgłoszenie: ${o.confirmations} ${plural(o.confirmations, 'osoba', 'osoby', 'osób')}, '
        '${credibilityLabel(o.level)}, sprzed $age.';
  }

  @override
  Widget build(BuildContext context) {
    return DecisionBanner(
      icon: Icons.alt_route_outlined,
      title: 'Objazd: +${reroute.addedMinutes} min',
      detail: detailText(reroute, now ?? DateTime.now()),
      info: reroute.obstruction.info,
      positiveLabel: 'Jadę objazdem',
      negativeLabel: 'Zostaję',
      onPositive: () => onAnswer(true),
      onNegative: () => onAnswer(false),
    );
  }
}

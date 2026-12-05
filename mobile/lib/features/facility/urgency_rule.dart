// Reguła pilności z docs/spec/04-planista.md, sekcja 1 (ta sama co na serwerze i w mocku).

import '../../contracts/models.dart';

Urgency urgencyForNeed({required int lastsMin, required bool lifeThreat}) {
  if (lifeThreat || lastsMin <= 120) return Urgency.critical;
  if (lastsMin <= 360) return Urgency.high;
  if (lastsMin <= 1440) return Urgency.normal;
  return Urgency.low;
}

/// Domyślna ilość zgłoszenia na produkt, w jednostkach ładunkowych (`productUnit`).
int defaultNeedQty(Product p) => switch (p) {
      Product.water => 4,
      Product.food => 4,
      Product.meds => 2,
      Product.fuel => 2,
      Product.blankets => 10,
      Product.generator => 1,
    };

/// Wartości „Na ile wystarczy?” w minutach (07 §6).
const lastsOptions = <int>[60, 120, 360, 720, 1440];

String lastsLabel(int min) => '${min ~/ 60} h';

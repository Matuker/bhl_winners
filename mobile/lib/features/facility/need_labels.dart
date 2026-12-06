// Etykiety ilości zgłoszenia (placówka): krótka forma do podsumowania i pełna z jednostką ładunkową.

import '../../contracts/models.dart';
import '../../ui/ui.dart';

/// Ilość z krótką nazwą jednostki w polskiej odmianie: „1 paleta”, „4 palety”, „6 palet”.
String needCountLabel(Product product, int qty) {
  final (one, few, many) = switch (product) {
    Product.water => ('paleta', 'palety', 'palet'),
    Product.food => ('skrzynia', 'skrzynie', 'skrzyń'),
    Product.meds => ('zestaw', 'zestawy', 'zestawów'),
    Product.fuel => ('beczka', 'beczki', 'beczek'),
    Product.blankets => ('paczka', 'paczki', 'paczek'),
    Product.generator => ('szt.', 'szt.', 'szt.'),
  };

  return '$qty ${plural(qty, one, few, many)}';
}

/// Ilość z pełną jednostką ładunkową: „4 × paleta 500 l”. Sztuki bez znaku mnożenia: „1 szt.”.
String needQtyLabel(Product product, int qty) =>
    product == Product.generator ? needCountLabel(product, qty) : '$qty × ${productUnit(product)}';

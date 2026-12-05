import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/ui.dart';

/// ZAŚLEPKA paczki S2: ekran startowy placówki (moja placówka).
/// Zastępuje ją właściwa paczka (nazwa pliku i klasy bez zmian). Treść bez Scaffold:
/// powłoka dodaje pasek łączności, nagłówek roli i dolną nawigację.
class FacilityHome extends ConsumerWidget {
  const FacilityHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return const Center(child: Text('Moja placówka', style: SzText.title));
  }
}

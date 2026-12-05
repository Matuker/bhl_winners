import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/ui.dart';

/// ZAŚLEPKA paczki S2: ekran startowy magazyniera (mój magazyn).
/// Zastępuje ją właściwa paczka (nazwa pliku i klasy bez zmian). Treść bez Scaffold:
/// powłoka dodaje pasek łączności, nagłówek roli i dolną nawigację.
class WarehouseHome extends ConsumerWidget {
  const WarehouseHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return const Center(child: Text('Mój magazyn', style: SzText.title));
  }
}

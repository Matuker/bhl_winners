import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/ui.dart';

/// ZAŚLEPKA paczki S2: ekran startowy mieszkańca (mapa pomocy).
/// Zastępuje ją właściwa paczka (nazwa pliku i klasy bez zmian). Treść bez Scaffold:
/// powłoka dodaje pasek łączności, nagłówek roli i dolną nawigację.
class ResidentHome extends ConsumerWidget {
  const ResidentHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return const Center(child: Text('Mapa pomocy', style: SzText.title));
  }
}

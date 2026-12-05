import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/ui.dart';

/// ZAŚLEPKA paczki S2: aktywacja urządzenia (kod dla sztabu, stan nadania roli).
/// Zastępuje ją właściwa paczka (nazwa pliku i klasy bez zmian). Ekran pełny (ze Scaffold).
class ActivationScreen extends ConsumerWidget {
  const ActivationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Aktywacja urządzenia')),
      body: const Center(child: Text('Aktywacja urządzenia', style: SzText.title)),
    );
  }
}

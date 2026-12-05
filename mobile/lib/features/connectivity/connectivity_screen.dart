import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/ui.dart';

/// ZAŚLEPKA paczki S2: ekran łączności i diagnostyki (wspólny dla ról).
/// Zastępuje ją właściwa paczka (nazwa pliku i klasy bez zmian). Ekran pełny (ze Scaffold).
class ConnectivityScreen extends ConsumerWidget {
  const ConnectivityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Łączność')),
      body: const Center(child: Text('Łączność', style: SzText.title)),
    );
  }
}

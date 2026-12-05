import 'package:flutter/material.dart';

import '../ui/ui.dart';

/// Miejsce na ekran, którego jeszcze nikt nie napisał. Mówi o tym wprost.
class PlannedScreen extends StatelessWidget {
  const PlannedScreen(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(SzSpace.s24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: SzText.title),
          const SizedBox(height: SzSpace.s8),
          const Text('Ekran w przygotowaniu.', style: SzText.caption),
        ],
      ),
    );
  }
}

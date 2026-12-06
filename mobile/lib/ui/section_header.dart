import 'package:flutter/material.dart';

import 'tokens.dart';

/// Nagłówek sekcji listy: 14/w600 wersalikami ([SzText.sectionLabel]), żeby treść dominowała nad etykietą.
/// Wersaliki robi komponent; [title] podaje się zwykłym zapisem (czytnik ekranu dostaje go bez zmian).
/// Bez poziomego wcięcia: o odstępie od krawędzi decyduje rodzic.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final trailing = this.trailing;

    return Padding(
      padding: const EdgeInsets.only(top: SzSpace.s24, bottom: SzSpace.s8),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              label: title,
              excludeSemantics: true,
              child: Text(title.toUpperCase(), style: SzText.sectionLabel),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: SzSpace.s12), trailing],
        ],
      ),
    );
  }
}

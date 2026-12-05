import 'package:flutter/material.dart';

import 'tokens.dart';

/// Nagłówek sekcji listy. Hierarchia rozmiarem i grubością, nie kolorem.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(SzSpace.s16, SzSpace.s24, SzSpace.s16, SzSpace.s8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: SzText.title),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: SzSpace.s12), trailing!],
        ],
      ),
    );
  }
}

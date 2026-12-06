import 'package:flutter/material.dart';

import 'tokens.dart';

/// Wiersz „etykieta + wartość”, opcjonalnie z ikoną i dodatkiem (np. `AgeTag`) pod wartością.
/// Układ pionowy, żeby przy większej skali tekstu nic się nie ucinało.
class InfoRow extends StatelessWidget {
  const InfoRow({super.key, required this.label, required this.value, this.icon, this.footer, this.onTap});

  final String label;
  final String value;
  final IconData? icon;

  /// Np. `AgeTag` informacji.
  final Widget? footer;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final footer = this.footer;
    final onTap = this.onTap;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16, vertical: SzSpace.s12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Padding(
              padding: const EdgeInsets.only(top: SzSpace.s4),
              child: Icon(icon, size: SzSize.icon, color: SzColors.textSecondary),
            ),
            const SizedBox(width: SzSpace.s16),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: SzText.caption),
                const SizedBox(height: SzSpace.s4),
                Text(value, style: SzText.body),
                if (footer != null) ...[const SizedBox(height: SzSpace.s4), footer],
              ],
            ),
          ),
        ],
      ),
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: SzSize.touch),
      child: onTap == null ? content : InkWell(onTap: onTap, child: content),
    );
  }
}

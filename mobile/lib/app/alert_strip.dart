// Jednowierszowy pasek powiadomienia w powłoce, nad treścią zakładki. Płaski, bez ozdobników:
// pilność to kolor + ikona + słowo ("Alarm"), nie sam kolor.

import 'package:flutter/material.dart';

import '../ui/ui.dart';

class AlertStrip extends StatelessWidget {
  const AlertStrip({
    super.key,
    required this.icon,
    required this.text,
    required this.actionLabel,
    required this.onAction,
    required this.onDismiss,
    this.critical = false,
    this.badge,
  });

  final IconData icon;
  final String text;
  final String actionLabel;
  final VoidCallback onAction;
  final VoidCallback onDismiss;

  /// Alarm: kolor krytyczny, ikona i słowo "Alarm".
  final bool critical;

  /// Np. "+2" przy kilku nieprzeczytanych.
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final color = critical ? SzColors.critical : SzColors.textSecondary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(SzSpace.s8, SzSpace.s8, SzSpace.s8, 0),
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Surface(
          padding: const EdgeInsets.only(left: SzSpace.s12),
          borderColor: critical ? SzColors.critical : SzColors.border,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: SzSize.touch),
            child: Row(
              children: [
                Icon(icon, size: SzSize.icon, color: color),
                const SizedBox(width: SzSpace.s8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text.rich(
                        TextSpan(children: [
                          if (critical)
                            TextSpan(
                              text: 'Alarm  ',
                              style: SzText.bodyStrong.copyWith(color: SzColors.critical),
                            ),
                          TextSpan(text: text),
                          if (badge != null)
                            TextSpan(text: '  $badge', style: SzText.caption),
                        ]),
                        style: SzText.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: onAction,
                  child: Text(actionLabel),
                ),
                IconButton(
                  tooltip: 'Odrzuć',
                  iconSize: SzSize.icon,
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  icon: const Icon(Icons.close),
                  onPressed: onDismiss,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

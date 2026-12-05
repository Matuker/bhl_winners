import 'dart:async';

import 'package:flutter/material.dart';

import 'big_action_button.dart';
import 'tokens.dart';

/// Spokojne, pełnoekranowe potwierdzenie: „Zapisane”, „Rola nadana przez sztab”.
/// Bez animacji, bez wyśrodkowanych haseł; treść wyrównana do lewej.
class FullScreenConfirmation extends StatelessWidget {
  const FullScreenConfirmation({
    super.key,
    required this.title,
    this.detail = '',
    this.continueLabel = 'Dalej',
    this.onContinue,
  });

  final String title;
  final String detail;
  final String continueLabel;

  /// Brak = bez przycisku (potwierdzenie zamyka się samo).
  final VoidCallback? onContinue;

  /// Pokazuje potwierdzenie na całym ekranie; zamyka je przycisk albo `autoCloseAfter`.
  static Future<void> show(
    BuildContext context, {
    required String title,
    String detail = '',
    Duration? autoCloseAfter,
  }) {
    final navigator = Navigator.of(context);
    final route = MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (ctx) => Scaffold(
        body: SafeArea(
          child: FullScreenConfirmation(
            title: title,
            detail: detail,
            onContinue: () => Navigator.of(ctx).maybePop(),
          ),
        ),
      ),
    );
    if (autoCloseAfter != null) {
      Timer(autoCloseAfter, () {
        if (route.isActive) navigator.removeRoute(route);
      });
    }
    return navigator.push(route);
  }

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.all(SzSpace.s24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Spacer(),
                const Icon(Icons.check_circle_outline, size: 64, color: SzColors.positive),
                const SizedBox(height: SzSpace.s24),
                Semantics(liveRegion: true, child: Text(title, style: SzText.display)),
                if (detail.isNotEmpty) ...[
                  const SizedBox(height: SzSpace.s12),
                  Text(detail, style: SzText.body.copyWith(color: SzColors.textSecondary)),
                ],
                const Spacer(),
                if (onContinue != null) BigActionButton(label: continueLabel, onPressed: onContinue),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

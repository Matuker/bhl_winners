import 'package:flutter/material.dart';

import 'icon_tile.dart';
import 'labels.dart';
import 'tokens.dart';

/// Krótki baner po odrzuceniu komunikatu (spec 07 §6): „Odrzucono 1 komunikat: nieważny podpis”.
/// Powłoka pokazuje go pod paskiem łączności na kilka sekund, gdy rośnie liczba odrzuceń.
class RejectionNotice extends StatelessWidget {
  const RejectionNotice({super.key, required this.count, required this.reason});

  final int count;

  /// Polska etykieta przyczyny, np. „nieważny podpis”.
  final String reason;

  /// „Odrzucono 1 komunikat: …”, „Odrzucono 3 komunikaty: …”, „Odrzucono 5 komunikatów: …”.
  static String message(int count, String reason) =>
      'Odrzucono $count ${plural(count, 'komunikat', 'komunikaty', 'komunikatów')}: $reason';

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: SzColors.surface,
          border: Border(
            bottom: BorderSide(color: SzColors.critical, width: SzSize.border),
          ),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: SzSize.touch),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16, vertical: SzSpace.s8),
            child: Row(
              children: [
                const IconTile(icon: Icons.gpp_bad_outlined, color: SzColors.critical),
                const SizedBox(width: SzSpace.s12),
                Expanded(child: Text(message(count, reason), style: SzText.bodyStrong)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

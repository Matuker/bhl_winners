import 'package:flutter/material.dart';

import '../../contracts/models.dart';
import '../../ui/ui.dart';

/// Pasek na górze „Mojego magazynu”: czy stan dotarł do sztabu i czy telefon widzi serwer.
/// Stan magazynu idzie wyłącznie bezpośrednio na serwer (nigdy przez mesh).
class HqReachBanner extends StatelessWidget {
  const HqReachBanner({super.key, required this.stock, required this.sync, this.now});

  final List<StockVM> stock;
  final SyncStatus? sync;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final waiting = stock.any((s) => s.reachedHqAt == null);
    final String headline;
    if (waiting) {
      headline = 'Czeka na łączność ze sztabem';
    } else {
      final oldest = stock.map((s) => s.reachedHqAt!).reduce((a, b) => a.isBefore(b) ? a : b);
      final age = (now ?? DateTime.now()).difference(oldest);
      headline = age.inMinutes < 1 ? 'Stan dotarł do sztabu: przed chwilą' : 'Stan dotarł do sztabu: ${formatAge(age)} temu';
    }

    final String serverLine;
    if (sync == null) {
      serverLine = 'Serwer: brak danych';
    } else if (sync!.serverCut) {
      serverLine = 'Serwer niedostępny (odcięty). Stan nie wyjdzie, dopóki go nie przywrócisz.';
    } else if (sync!.lastServerContact == null) {
      serverLine = 'Telefon nie widział jeszcze serwera. Stan idzie tylko bezpośrednio na serwer.';
    } else {
      final age = (now ?? DateTime.now()).difference(sync!.lastServerContact!);
      serverLine = 'Serwer widoczny: ${age.inMinutes < 1 ? 'przed chwilą' : '${formatAge(age)} temu'}';
    }

    return Surface(
      borderColor: waiting ? SzColors.warning : SzColors.border,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            waiting ? Icons.hourglass_empty_outlined : Icons.cloud_done_outlined,
            size: SzSize.icon,
            color: waiting ? SzColors.warning : SzColors.positive,
          ),
          const SizedBox(width: SzSpace.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(headline, style: SzText.bodyStrong),
                const SizedBox(height: SzSpace.s4),
                Text(serverLine, style: SzText.caption),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Przycisk − / + o celu dotyku 56 dp.
class StockStepButton extends StatelessWidget {
  const StockStepButton({super.key, required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: tooltip,
      excludeSemantics: true,
      child: Opacity(
        opacity: onPressed == null ? 0.4 : 1,
        child: Material(
          color: SzColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: SzRadius.normalAll,
            side: const BorderSide(color: SzColors.border, width: SzSize.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox(
              width: SzSize.touch,
              height: SzSize.touch,
              child: Icon(icon, size: SzSize.icon, color: SzColors.text),
            ),
          ),
        ),
      ),
    );
  }
}

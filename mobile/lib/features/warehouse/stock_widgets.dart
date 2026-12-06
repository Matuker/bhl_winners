import 'package:flutter/material.dart';

import '../../contracts/models.dart';
import '../../ui/ui.dart';

/// Pasek na górze „Mojego magazynu”: czy stan dotarł do sztabu i czy telefon widzi serwer.
/// Stan magazynu idzie wyłącznie bezpośrednio na serwer (nigdy przez mesh).
/// Stan niesie ikona i słowo; ramka ostrzegawcza tylko, gdy coś czeka.
class HqReachBanner extends StatelessWidget {
  const HqReachBanner({super.key, required this.stock, required this.sync, this.now});

  final List<StockVM> stock;
  final SyncStatus? sync;
  final DateTime? now;

  static String _getAgeText(Duration age) => age.inMinutes < 1 ? 'przed chwilą' : '${formatAge(age)} temu';

  /// Najstarsze dotarcie do sztabu; brak = któryś stan jeszcze czeka.
  static DateTime? _getOldestReach(List<StockVM> stock) {
    DateTime? oldest;
    for (final s in stock) {
      final at = s.reachedHqAt;
      if (at == null) return null;
      if (oldest == null || at.isBefore(oldest)) oldest = at;
    }

    return oldest;
  }

  @override
  Widget build(BuildContext context) {
    final at = now ?? DateTime.now();
    final oldest = stock.isEmpty ? null : _getOldestReach(stock);
    final waiting = oldest == null;
    final headline = oldest == null
        ? 'Czeka na łączność ze sztabem'
        : 'Stan dotarł do sztabu: ${_getAgeText(at.difference(oldest))}';

    final serverLine = switch (sync) {
      null => 'Serwer: brak danych',
      SyncStatus(serverCut: true) => 'Serwer niedostępny (odcięty). Stan nie wyjdzie, dopóki go nie przywrócisz.',
      SyncStatus(lastServerContact: null) =>
        'Telefon nie widział jeszcze serwera. Stan idzie tylko bezpośrednio na serwer.',
      SyncStatus(lastServerContact: final DateTime contact) =>
        'Serwer widoczny: ${_getAgeText(at.difference(contact))}',
    };

    return Surface(
      borderColor: waiting ? SzColors.warning : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconTile(
            icon: waiting ? Icons.hourglass_empty_outlined : Icons.cloud_done_outlined,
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

/// Przycisk − / + o celu dotyku 56 dp. Wyłączony: przygaszona ikona i zwykła ramka (bez przezroczystości).
class StockStepButton extends StatelessWidget {
  const StockStepButton({super.key, required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;

    return Semantics(
      button: true,
      enabled: enabled,
      label: tooltip,
      excludeSemantics: true,
      child: Material(
        color: enabled ? SzColors.surfaceRaised : SzColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: SzRadius.normalAll,
          side: BorderSide(color: enabled ? SzColors.borderStrong : SzColors.border, width: SzSize.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          highlightColor: SzColors.border,
          onTap: onPressed,
          child: SizedBox.square(
            dimension: SzSize.touch,
            child: Icon(icon, size: SzSize.icon, color: enabled ? SzColors.text : SzColors.textDim),
          ),
        ),
      ),
    );
  }
}

/// Stan zapisu jednej pozycji: ikona i słowo (czeka na sztab albo dotarło).
class StockReachLine extends StatelessWidget {
  const StockReachLine({super.key, required this.reached});

  final bool reached;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color color, String text) = reached
        ? (Icons.cloud_done_outlined, SzColors.positive, 'Dotarło do sztabu')
        : (Icons.hourglass_empty_outlined, SzColors.warning, 'Czeka na łączność ze sztabem');

    return Row(
      children: [
        Icon(icon, size: SzSize.iconSmall, color: color),
        const SizedBox(width: SzSpace.s8),
        Expanded(child: Text(text, style: SzText.labelStrong)),
      ],
    );
  }
}

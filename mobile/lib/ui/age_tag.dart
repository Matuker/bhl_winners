import 'dart:async';

import 'package:flutter/material.dart';

import '../contracts/models.dart';
import 'labels.dart';
import 'tokens.dart';

/// Przedziały wieku informacji (docs/spec/07-mobile.md, sekcja 5).
enum AgeBand {
  /// < 5 min: zielona kropka, tekst zwykły.
  fresh,

  /// 5–30 min: bez kropki, tekst zwykły.
  recent,

  /// 30 min – 2 h: bursztynowy, ikona zegara.
  aging,

  /// > 2 h: szary, dopisek „może być nieaktualne”.
  stale,
}

AgeBand ageBandFor(Duration age) {
  if (age.isNegative) age = Duration.zero;
  if (age < const Duration(minutes: 5)) return AgeBand.fresh;
  if (age < const Duration(minutes: 30)) return AgeBand.recent;
  if (age <= const Duration(hours: 2)) return AgeBand.aging;
  return AgeBand.stale;
}

/// Wiek i źródło informacji, np. „12 min · mesh”. Odświeża się co 30 s.
/// Na mapie ([onMap]) leży na nieprzezroczystej płytce, żeby nie ginął na podkładzie.
class AgeTag extends StatefulWidget {
  const AgeTag({super.key, required this.at, required this.via, this.now, this.onMap = false});

  AgeTag.fromInfo(InfoVM info, {Key? key, DateTime? now, bool onMap = false})
    : this(key: key, at: info.at, via: info.via, now: now, onMap: onMap);

  final DateTime at;
  final Via via;

  /// Stały „teraz” (testy, wzornik). Domyślnie zegar systemowy.
  final DateTime? now;

  /// Wariant na mapę: płytka [SzColors.scrim] pod tekstem.
  final bool onMap;

  @override
  State<AgeTag> createState() => _AgeTagState();
}

class _AgeTagState extends State<AgeTag> {
  Timer? _timer;

  static const Duration _refresh = Duration(seconds: 30);

  @override
  void initState() {
    super.initState();
    if (widget.now == null) {
      _timer = Timer.periodic(_refresh, (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final age = (widget.now ?? DateTime.now()).difference(widget.at);
    final band = ageBandFor(age);
    final text = '${formatAge(age)} · ${viaLabel(widget.via)}';

    final Color color = switch (band) {
      AgeBand.fresh || AgeBand.recent => SzColors.text,
      AgeBand.aging => SzColors.warning,
      AgeBand.stale => SzColors.textDim,
    };
    final style = SzText.label.copyWith(color: color);

    final Widget? lead = switch (band) {
      AgeBand.fresh => const _Dot(color: SzColors.positive),
      AgeBand.aging => const Icon(Icons.schedule_outlined, size: SzSize.iconSmall, color: SzColors.warning),
      _ => null,
    };

    final tag = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: SzSpace.s8,
      runSpacing: SzSpace.s4,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (lead != null) ...[lead, const SizedBox(width: SzSpace.s4)],
            // W wąskiej płytce (znacznik na mapie) tekst się zawija zamiast przepełniać wiersz.
            Flexible(child: Text(text, style: style)),
          ],
        ),
        if (band == AgeBand.stale) Text('może być nieaktualne', style: style),
      ],
    );

    if (!widget.onMap) return tag;

    return DecoratedBox(
      decoration: BoxDecoration(color: SzColors.scrim, borderRadius: SzRadius.smallAll),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: SzSpace.s8, vertical: SzSpace.s4),
        child: tag,
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});

  final Color color;

  static const double _size = 8;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _size,
      height: _size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

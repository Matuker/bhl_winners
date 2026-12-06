import 'dart:async';

import 'package:flutter/material.dart';

import 'big_action_button.dart';
import 'tokens.dart';

/// Spokojne, pełnoekranowe potwierdzenie: „Zapisane”, „Rola nadana przez sztab”.
/// Treść wyrównana do lewej; pod tytułem fakty (co zapisano), niżej opis.
/// Wejście: zanikanie 0→1 i skala ikony 0,9→1 w [SzMotion.slow], bez odbicia.
class FullScreenConfirmation extends StatefulWidget {
  const FullScreenConfirmation({
    super.key,
    required this.title,
    this.detail = '',
    this.facts = const [],
    this.continueLabel = 'Dalej',
    this.onContinue,
  });

  final String title;
  final String detail;

  /// Linie faktów pod tytułem, np. „Woda · 4 × paleta 500 l”, „wystarczy na 2 h”.
  final List<String> facts;
  final String continueLabel;

  /// Brak = bez przycisku (potwierdzenie zamyka się samo).
  final VoidCallback? onContinue;

  /// Pokazuje potwierdzenie na całym ekranie; zamyka je przycisk albo `autoCloseAfter`.
  static Future<void> show(
    BuildContext context, {
    required String title,
    String detail = '',
    List<String> facts = const [],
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
            facts: facts,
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
  State<FullScreenConfirmation> createState() => _FullScreenConfirmationState();
}

class _FullScreenConfirmationState extends State<FullScreenConfirmation> with SingleTickerProviderStateMixin {
  late final AnimationController _enter;
  late final Animation<double> _fade;
  late final Animation<double> _iconScale;

  static const double _iconSize = 64;
  static const double _iconScaleFrom = 0.9;

  @override
  void initState() {
    super.initState();
    _enter = AnimationController(vsync: this, duration: SzMotion.slow)..forward();
    _fade = CurvedAnimation(parent: _enter, curve: SzMotion.enter);
    _iconScale = Tween<double>(begin: _iconScaleFrom, end: 1).animate(_fade);
  }

  @override
  void dispose() {
    _enter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onContinue = widget.onContinue;

    return FadeTransition(
      opacity: _fade,
      child: CustomScrollView(
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.all(SzSpace.s24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Spacer(),
                  ScaleTransition(
                    scale: _iconScale,
                    alignment: Alignment.centerLeft,
                    child: const Icon(Icons.check_circle_outline, size: _iconSize, color: SzColors.positive),
                  ),
                  const SizedBox(height: SzSpace.s24),
                  Semantics(liveRegion: true, header: true, child: Text(widget.title, style: SzText.display)),
                  if (widget.facts.isNotEmpty) ...[
                    const SizedBox(height: SzSpace.s16),
                    ...widget.facts.map(
                      (fact) => Padding(
                        padding: const EdgeInsets.only(bottom: SzSpace.s4),
                        child: Text(fact, style: SzText.title),
                      ),
                    ),
                  ],
                  if (widget.detail.isNotEmpty) ...[
                    const SizedBox(height: SzSpace.s12),
                    Text(widget.detail, style: SzText.body.copyWith(color: SzColors.textSecondary)),
                  ],
                  const Spacer(),
                  if (onContinue != null) BigActionButton(label: widget.continueLabel, onPressed: onContinue),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

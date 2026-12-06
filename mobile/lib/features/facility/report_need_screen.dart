import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';
import 'choice_chips.dart';
import 'need_labels.dart';
import 'urgency_rule.dart';

/// Zgłoszenie zapisane lokalnie: z niego powstają fakty na ekranie „Zapisane.”.
typedef _SentNeed = ({Product product, int qty, int lastsMin, bool lifeThreat});

/// Zgłoś potrzebę (07 §6): kafel produktu → „Na ile wystarczy?” → Wyślij.
/// Przy wartościach domyślnych ilości to 3 dotknięcia. Zapis jest lokalny i natychmiastowy.
/// „Wyślij” i jednolinijkowe podsumowanie zgłoszenia są przypięte na dole, więc po wyborze
/// produktu i czasu widać je bez przewijania.
class ReportNeedScreen extends ConsumerStatefulWidget {
  const ReportNeedScreen({super.key});

  @override
  ConsumerState<ReportNeedScreen> createState() => _ReportNeedScreenState();
}

class _ReportNeedScreenState extends ConsumerState<ReportNeedScreen> {
  Product? _product;
  int _qty = 1;
  int? _lastsMin;
  bool _lifeThreat = false;
  _SentNeed? _sent;
  bool _sending = false;

  static const int _maxQty = 99;

  void _selectProduct(Product product) => setState(() {
    _product = product;
    _qty = defaultNeedQty(product);
  });

  void _changeQty(int qty) => setState(() => _qty = qty);

  void _changeLasts(int? minutes) => setState(() => _lastsMin = minutes);

  void _changeLifeThreat(bool value) => setState(() => _lifeThreat = value);

  void _reset() => setState(() {
    _product = null;
    _lastsMin = null;
    _lifeThreat = false;
    _sent = null;
  });

  Future<void> _send() async {
    final product = _product;
    final lastsMin = _lastsMin;
    if (product == null || lastsMin == null || _sending) return;

    final need = (product: product, qty: _qty, lastsMin: lastsMin, lifeThreat: _lifeThreat);
    _sending = true;

    await ref
        .read(appRepositoryProvider)
        .reportNeed(product: need.product, qty: need.qty, lastsMin: need.lastsMin, lifeThreat: need.lifeThreat);
    _sending = false;
    if (mounted) setState(() => _sent = need);
  }

  @override
  Widget build(BuildContext context) {
    final sent = _sent;
    if (sent != null) {
      return FullScreenConfirmation(
        title: 'Zapisane.',
        facts: _factsOf(sent),
        detail: 'Wyślemy, gdy pojawi się łączność.',
        continueLabel: 'Nowe zgłoszenie',
        onContinue: _reset,
      );
    }

    final product = _product;
    final lastsMin = _lastsMin;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(SzSpace.s16),
            children: [
              Semantics(header: true, child: const Text('Zgłoś potrzebę', style: SzText.headline)),
              const SizedBox(height: SzSpace.s16),
              _ProductGrid(selected: product, onSelected: _selectProduct),
              if (product != null) ...[
                const SectionHeader('Ilość'),
                _QuantityStepper(product: product, qty: _qty, max: _maxQty, onChanged: _changeQty),
                const SectionHeader('Na ile wystarczy?'),
                LastsChooser(selected: lastsMin, onChanged: _changeLasts),
                const SizedBox(height: SzSpace.s8),
                _LifeThreatToggle(value: _lifeThreat, onChanged: _changeLifeThreat),
              ],
            ],
          ),
        ),
        _SendDock(
          summary: _NeedSummary(product: product, qty: _qty, lastsMin: lastsMin, lifeThreat: _lifeThreat),
          onSend: product != null && lastsMin != null ? _send : null,
        ),
      ],
    );
  }
}

/// Fakty o zapisanym zgłoszeniu, wprost z formularza: co i ile, na ile wystarczy, pilność.
List<String> _factsOf(_SentNeed need) {
  final urgency = urgencyLabel(urgencyForNeed(lastsMin: need.lastsMin, lifeThreat: need.lifeThreat));

  return [
    '${productLabel(need.product)} · ${needQtyLabel(need.product, need.qty)}',
    'Wystarczy na ${lastsLabel(need.lastsMin)}',
    'Pilność: ${urgency.toLowerCase()}',
    if (need.lifeThreat) 'Zagrożenie życia',
  ];
}

/// Kafle produktów w dwóch kolumnach; kafle w rzędzie mają równą wysokość.
class _ProductGrid extends StatelessWidget {
  const _ProductGrid({required this.selected, required this.onSelected});

  final Product? selected;
  final ValueChanged<Product> onSelected;

  static const int _columns = 2;

  @override
  Widget build(BuildContext context) {
    const products = Product.values;
    final rows = [
      for (var i = 0; i < products.length; i += _columns) products.sublist(i, math.min(i + _columns, products.length)),
    ];

    return Column(
      spacing: SzSpace.s8,
      children: rows
          .map(
            (row) => IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: SzSpace.s8,
                children: row
                    .map(
                      (product) => Expanded(
                        child: ProductTile(
                          product: product,
                          selected: product == selected,
                          onTap: () => onSelected(product),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
          )
          .toList(),
    );
  }
}

/// Ilość w jednostkach ładunkowych: − / liczba z jednostką / +.
class _QuantityStepper extends StatelessWidget {
  const _QuantityStepper({required this.product, required this.qty, required this.max, required this.onChanged});

  final Product product;
  final int qty;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      StepButton(icon: Icons.remove, tooltip: 'Mniej', onPressed: qty > 1 ? () => onChanged(qty - 1) : null),
      Expanded(
        child: Column(
          children: [
            Text('$qty', style: SzText.number),
            Text(productUnit(product), style: SzText.caption, textAlign: TextAlign.center),
          ],
        ),
      ),
      StepButton(icon: Icons.add, tooltip: 'Więcej', onPressed: qty < max ? () => onChanged(qty + 1) : null),
    ],
  );
}

/// Przełącznik „Zagrożenie życia” na całej szerokości wiersza (cel dotyku 56 dp).
class _LifeThreatToggle extends StatelessWidget {
  const _LifeThreatToggle({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    toggled: value,
    label: 'Zagrożenie życia',
    onTap: () => onChanged(!value),
    excludeSemantics: true,
    child: InkWell(
      borderRadius: SzRadius.normalAll,
      onTap: () => onChanged(!value),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: SzSize.touch),
        child: Row(
          children: [
            const Icon(Icons.report_outlined, size: SzSize.icon, color: SzColors.critical),
            const SizedBox(width: SzSpace.s16),
            const Expanded(child: Text('Zagrożenie życia', style: SzText.bodyStrong)),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    ),
  );
}

/// Jedna linia podsumowania nad „Wyślij”: „Woda · 4 palety · 2 h · Pilność: Krytyczna”.
/// Dopóki formularz nie jest gotowy, mówi, czego brakuje (dlatego „Wyślij” jest nieaktywny).
class _NeedSummary extends StatelessWidget {
  const _NeedSummary({required this.product, required this.qty, required this.lastsMin, required this.lifeThreat});

  final Product? product;
  final int qty;
  final int? lastsMin;
  final bool lifeThreat;

  @override
  Widget build(BuildContext context) {
    final product = this.product;
    final lastsMin = this.lastsMin;
    if (product == null) return const Text('Wybierz produkt.', style: SzText.caption);

    final what = '${productLabel(product)} · ${needCountLabel(product, qty)}';
    if (lastsMin == null) {
      return Wrap(
        spacing: SzSpace.s4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(what, style: SzText.bodyStrong),
          const Text('· wybierz, na ile wystarczy', style: SzText.caption),
        ],
      );
    }

    return Wrap(
      spacing: SzSpace.s4,
      runSpacing: SzSpace.s4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('$what · ${lastsLabel(lastsMin)}', style: SzText.bodyStrong),
        const Text('· Pilność:', style: SzText.caption),
        UrgencyTag(
          urgency: urgencyForNeed(lastsMin: lastsMin, lifeThreat: lifeThreat),
        ),
      ],
    );
  }
}

/// Dół ekranu przypięty pod listą: podsumowanie i główna akcja „Wyślij”.
class _SendDock extends StatelessWidget {
  const _SendDock({required this.summary, required this.onSend});

  final Widget summary;
  final VoidCallback? onSend;

  /// Wysokość linii podsumowania niezależna od jej stanu: przycisk nie skacze przy wyborze.
  static const double _summaryMinHeight = SzSize.icon;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: SzColors.background,
      border: Border(
        top: BorderSide(color: SzColors.border, width: SzSize.border),
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(SzSpace.s16, SzSpace.s12, SzSpace.s16, SzSpace.s16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _summaryMinHeight),
            child: Align(alignment: AlignmentDirectional.centerStart, child: summary),
          ),
          const SizedBox(height: SzSpace.s12),
          BigActionButton(label: 'Wyślij', icon: Icons.send_outlined, onPressed: onSend),
        ],
      ),
    ),
  );
}

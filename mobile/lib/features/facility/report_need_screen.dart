import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';
import 'choice_chips.dart';
import 'urgency_rule.dart';

/// Zgłoś potrzebę (07 §6): kafel produktu → „Na ile wystarczy?” → Wyślij.
/// Przy wartościach domyślnych ilości to 3 dotknięcia. Zapis jest lokalny i natychmiastowy.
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
  bool _sent = false;
  bool _sending = false;

  void _select(Product p) => setState(() {
        _product = p;
        _qty = defaultNeedQty(p);
      });

  void _reset() => setState(() {
        _product = null;
        _lastsMin = null;
        _lifeThreat = false;
        _sent = false;
      });

  Future<void> _send() async {
    final product = _product;
    final lasts = _lastsMin;
    if (product == null || lasts == null || _sending) return;
    _sending = true;
    await ref.read(appRepositoryProvider).reportNeed(
          product: product,
          qty: _qty,
          lastsMin: lasts,
          lifeThreat: _lifeThreat,
        );
    _sending = false;
    if (mounted) setState(() => _sent = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_sent) {
      return FullScreenConfirmation(
        title: 'Zapisane.',
        detail: 'Wyślemy, gdy pojawi się łączność.',
        continueLabel: 'Nowe zgłoszenie',
        onContinue: _reset,
      );
    }
    final product = _product;
    final ready = product != null && _lastsMin != null;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(SzSpace.s16),
            children: [
              const Text('Zgłoś potrzebę', style: SzText.headline),
              const SizedBox(height: SzSpace.s16),
              LayoutBuilder(
                builder: (context, c) {
                  final w = (c.maxWidth - SzSpace.s8) / 2;
                  return Wrap(
                    spacing: SzSpace.s8,
                    runSpacing: SzSpace.s8,
                    children: [
                      for (final p in Product.values)
                        SizedBox(
                          width: w,
                          child: ProductTile(product: p, selected: p == product, onTap: () => _select(p)),
                        ),
                    ],
                  );
                },
              ),
              if (product != null) ...[
                const _Heading('Ilość'),
                Row(
                  children: [
                    StepButton(
                      icon: Icons.remove,
                      tooltip: 'Mniej',
                      onPressed: _qty > 1 ? () => setState(() => _qty--) : null,
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Text('$_qty', style: SzText.number),
                          Text(productUnit(product), style: SzText.caption, textAlign: TextAlign.center),
                        ],
                      ),
                    ),
                    StepButton(
                      icon: Icons.add,
                      tooltip: 'Więcej',
                      onPressed: _qty < 99 ? () => setState(() => _qty++) : null,
                    ),
                  ],
                ),
                const _Heading('Na ile wystarczy?'),
                LastsChooser(selected: _lastsMin, onChanged: (m) => setState(() => _lastsMin = m)),
                const SizedBox(height: SzSpace.s16),
                Semantics(
                  toggled: _lifeThreat,
                  label: 'Zagrożenie życia',
                  excludeSemantics: true,
                  child: InkWell(
                    onTap: () => setState(() => _lifeThreat = !_lifeThreat),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: SzSize.touch),
                      child: Row(
                        children: [
                          const Icon(Icons.report_outlined, size: SzSize.icon, color: SzColors.critical),
                          const SizedBox(width: SzSpace.s16),
                          const Expanded(child: Text('Zagrożenie życia', style: SzText.bodyStrong)),
                          Switch(value: _lifeThreat, onChanged: (v) => setState(() => _lifeThreat = v)),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_lastsMin != null) ...[
                  const SizedBox(height: SzSpace.s16),
                  Surface(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Pilność zgłoszenia', style: SzText.caption),
                        const SizedBox(height: SzSpace.s4),
                        UrgencyTag(urgency: urgencyForNeed(lastsMin: _lastsMin!, lifeThreat: _lifeThreat)),
                        const SizedBox(height: SzSpace.s4),
                        Text('Wystarczy na ${lastsLabel(_lastsMin!)}', style: SzText.caption),
                      ],
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(SzSpace.s16),
          child: BigActionButton(label: 'Wyślij', icon: Icons.send_outlined, onPressed: ready ? _send : null),
        ),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: SzSpace.s24, bottom: SzSpace.s8),
        child: Semantics(header: true, child: Text(title, style: SzText.title)),
      );
}

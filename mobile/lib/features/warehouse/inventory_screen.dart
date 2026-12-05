import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';

/// Inwentaryzacja (07 §6): produkt → nowa wartość bezwzględna → Zapisz.
class InventoryScreen extends ConsumerStatefulWidget {
  const InventoryScreen({super.key});

  @override
  ConsumerState<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends ConsumerState<InventoryScreen> {
  Product? _product;
  String _digits = '';
  bool _saved = false;

  static const _maxDigits = 5;

  void _press(String d) {
    if (_digits.length >= _maxDigits) return;
    setState(() => _digits = _digits == '0' ? d : _digits + d);
  }

  void _back() {
    if (_digits.isEmpty) return;
    setState(() => _digits = _digits.substring(0, _digits.length - 1));
  }

  Future<void> _save() async {
    final p = _product;
    if (p == null || _digits.isEmpty) return;
    await ref.read(appRepositoryProvider).setStock(p, int.parse(_digits));
    if (mounted) setState(() => _saved = true);
  }

  void _reset() => setState(() {
        _product = null;
        _digits = '';
        _saved = false;
      });

  @override
  Widget build(BuildContext context) {
    if (_saved) {
      return FullScreenConfirmation(
        title: 'Zapisane.',
        detail: 'Stan trafi do sztabu bezpośrednio na serwer, gdy telefon go zobaczy.',
        continueLabel: 'Dalej',
        onContinue: _reset,
      );
    }
    final stock = ref.watch(myStockProvider).value ?? const <StockVM>[];
    final product = _product;
    if (product == null) return _picker(stock);

    final current = stock.where((s) => s.product == product).map((s) => s.qty).firstOrNull;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(SzSpace.s16),
            children: [
              Row(
                children: [
                  Expanded(child: Text('Inwentaryzacja', style: SzText.headline)),
                  TextButton(
                    style: TextButton.styleFrom(minimumSize: const Size(SzSize.touch, SzSize.touch)),
                    onPressed: _reset,
                    child: const Text('Zmień produkt'),
                  ),
                ],
              ),
              const SizedBox(height: SzSpace.s8),
              Row(
                children: [
                  Icon(productIcon(product), size: SzSize.icon),
                  const SizedBox(width: SzSpace.s12),
                  Expanded(child: Text(productLabel(product), style: SzText.title)),
                ],
              ),
              Text('${productUnit(product)}${current == null ? '' : ' · w systemie: $current'}', style: SzText.caption),
              const SizedBox(height: SzSpace.s16),
              Surface(
                child: Semantics(
                  liveRegion: true,
                  label: 'Nowy stan',
                  child: Text(_digits.isEmpty ? '—' : _digits, style: SzText.display, textAlign: TextAlign.center),
                ),
              ),
              const SizedBox(height: SzSpace.s16),
              _Keypad(onDigit: _press, onBackspace: _back),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(SzSpace.s16),
          child: BigActionButton(
            label: 'Zapisz',
            icon: Icons.save_outlined,
            onPressed: _digits.isEmpty ? null : _save,
          ),
        ),
      ],
    );
  }

  Widget _picker(List<StockVM> stock) {
    return ListView(
      padding: const EdgeInsets.all(SzSpace.s16),
      children: [
        const Text('Inwentaryzacja', style: SzText.headline),
        const SizedBox(height: SzSpace.s4),
        const Text('Wybierz produkt, potem wpisz stan z półki.', style: SzText.caption),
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
                    child: ProductTile(
                      product: p,
                      caption: _captionFor(stock, p),
                      onTap: () => setState(() => _product = p),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  String? _captionFor(List<StockVM> stock, Product p) {
    final s = stock.where((s) => s.product == p).firstOrNull;
    return s == null ? null : 'Stan: ${s.qty}';
  }
}

class _Keypad extends StatelessWidget {
  const _Keypad({required this.onDigit, required this.onBackspace});

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;

  @override
  Widget build(BuildContext context) {
    Widget key(String d) => _Key(label: d, onTap: () => onDigit(d));
    Widget row(List<Widget> keys) => Padding(
          padding: const EdgeInsets.only(bottom: SzSpace.s8),
          child: Row(
            children: [
              for (var i = 0; i < keys.length; i++) ...[
                if (i > 0) const SizedBox(width: SzSpace.s8),
                Expanded(child: keys[i]),
              ],
            ],
          ),
        );
    return Column(
      children: [
        row([key('1'), key('2'), key('3')]),
        row([key('4'), key('5'), key('6')]),
        row([key('7'), key('8'), key('9')]),
        row([
          const SizedBox(height: SzSize.touch),
          key('0'),
          _Key(icon: Icons.backspace_outlined, semantic: 'Usuń cyfrę', onTap: onBackspace),
        ]),
      ],
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({this.label, this.icon, this.semantic, required this.onTap});

  final String? label;
  final IconData? icon;
  final String? semantic;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semantic ?? label,
      excludeSemantics: true,
      child: Material(
        color: SzColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: SzRadius.normalAll,
          side: const BorderSide(color: SzColors.border, width: SzSize.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: SzSize.touch,
            child: Center(
              child: label != null ? Text(label!, style: SzText.number) : Icon(icon, size: SzSize.icon),
            ),
          ),
        ),
      ),
    );
  }
}

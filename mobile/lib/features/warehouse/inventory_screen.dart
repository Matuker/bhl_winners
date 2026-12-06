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
              // Wąski ekran: „Zmień produkt” schodzi pod tytuł zamiast łamać słowo w tytule.
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Inwentaryzacja', style: SzText.headline),
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(SzSize.touch, SzSize.touch),
                      splashFactory: NoSplash.splashFactory,
                    ),
                    onPressed: _reset,
                    child: const Text('Zmień produkt'),
                  ),
                ],
              ),
              const SizedBox(height: SzSpace.s8),
              _Readout(product: product, digits: _digits, current: current),
              const SizedBox(height: SzSpace.s16),
              _Keypad(onDigit: _press, onBackspace: _back),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(SzSpace.s16),
          child: BigActionButton(label: 'Zapisz', icon: Icons.save_outlined, onPressed: _digits.isEmpty ? null : _save),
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

/// Odczyt wpisywanej wartości: produkt, nowy stan dużą liczbą (tabelarycznie) i stan w systemie do porównania.
class _Readout extends StatelessWidget {
  const _Readout({required this.product, required this.digits, required this.current});

  final Product product;
  final String digits;

  /// Stan w systemie; brak = produktu jeszcze nie ma w magazynie.
  final int? current;

  @override
  Widget build(BuildContext context) {
    final current = this.current;

    return Surface(
      tone: SurfaceTone.raised,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(productIcon(product), size: SzSize.icon, color: SzColors.textSecondary),
              const SizedBox(width: SzSpace.s12),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: productLabel(product), style: SzText.title),
                      TextSpan(text: '  ${productUnit(product)}', style: SzText.caption),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: SzSpace.s16),
          ExcludeSemantics(child: Text('Nowy stan'.toUpperCase(), style: SzText.sectionLabel)),
          Semantics(
            liveRegion: true,
            label: 'Nowy stan',
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                digits.isEmpty ? '—' : digits,
                style: digits.isEmpty ? SzText.display.copyWith(color: SzColors.textDim) : SzText.display,
              ),
            ),
          ),
          if (current != null) Text('W systemie: $current', style: SzText.caption),
        ],
      ),
    );
  }
}

/// Klawiatura numeryczna 3 × 4: cyfry, „0” i „Usuń cyfrę”. Klawisze o celu dotyku 56 dp.
class _Keypad extends StatelessWidget {
  const _Keypad({required this.onDigit, required this.onBackspace});

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;

  static const List<List<String>> _digitRows = [
    ['1', '2', '3'],
    ['4', '5', '6'],
    ['7', '8', '9'],
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      spacing: SzSpace.s8,
      children: [
        ..._digitRows.map(
          (row) => _KeyRow(
            keys: row.map((d) => _Key(label: d, onTap: () => onDigit(d))).toList(),
          ),
        ),
        _KeyRow(
          keys: [
            const SizedBox(height: SzSize.touch),
            _Key(label: '0', onTap: () => onDigit('0')),
            _Key(icon: Icons.backspace_outlined, semantic: 'Usuń cyfrę', onTap: onBackspace),
          ],
        ),
      ],
    );
  }
}

/// Rząd klawiszy równej szerokości.
class _KeyRow extends StatelessWidget {
  const _KeyRow({required this.keys});

  final List<Widget> keys;

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: SzSpace.s8,
      children: keys.map((key) => Expanded(child: key)).toList(),
    );
  }
}

/// Klawisz: cyfra albo ikona. Dotykowy element: powierzchnia z ramką jak kafel produktu.
class _Key extends StatelessWidget {
  const _Key({this.label, this.icon, this.semantic, required this.onTap});

  final String? label;
  final IconData? icon;
  final String? semantic;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = this.label;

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
          splashFactory: NoSplash.splashFactory,
          highlightColor: SzColors.surfaceRaised,
          onTap: onTap,
          child: SizedBox(
            height: SzSize.touch,
            child: Center(
              child: label != null
                  ? Text(label, style: SzText.number)
                  : Icon(icon, size: SzSize.icon, color: SzColors.text),
            ),
          ),
        ),
      ),
    );
  }
}

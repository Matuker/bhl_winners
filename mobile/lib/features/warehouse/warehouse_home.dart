import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/app_repository.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';
import 'stock_widgets.dart';

/// Mój magazyn (07 §6): stan dużą liczbą, zarezerwowane, dostępne, „+ / −”.
/// Seria dotknięć daje jeden zapis `setStock` (krótkie opóźnienie).
class WarehouseHome extends ConsumerStatefulWidget {
  const WarehouseHome({super.key, this.saveDelay = const Duration(milliseconds: 800)});

  /// Opóźnienie zapisu po ostatnim dotknięciu „+ / −”.
  final Duration saveDelay;

  @override
  ConsumerState<WarehouseHome> createState() => _WarehouseHomeState();
}

class _WarehouseHomeState extends ConsumerState<WarehouseHome> {
  final Map<Product, int> _pending = {};
  final Map<Product, Timer> _timers = {};
  late AppRepository _repo;

  @override
  void dispose() {
    // Nie gubimy niezapisanej serii przy zmianie zakładki.
    for (final entry in _pending.entries.toList()) {
      _timers.remove(entry.key)?.cancel();
      _repo.setStock(entry.key, entry.value);
    }
    for (final t in _timers.values) {
      t.cancel();
    }
    super.dispose();
  }

  void _bump(StockVM s, int delta) {
    final next = ((_pending[s.product] ?? s.qty) + delta).clamp(0, 99999);
    setState(() => _pending[s.product] = next);
    _timers[s.product]?.cancel();
    _timers[s.product] = Timer(widget.saveDelay, () => _flush(s.product));
  }

  Future<void> _flush(Product p) async {
    final value = _pending[p];
    _timers.remove(p);
    if (value == null) return;
    await _repo.setStock(p, value);
    // Jeśli w trakcie zapisu doszły nowe dotknięcia, zostawiamy ich wartość.
    if (mounted && !_timers.containsKey(p)) setState(() => _pending.remove(p));
  }

  @override
  Widget build(BuildContext context) {
    _repo = ref.watch(appRepositoryProvider);
    final stock = ref.watch(myStockProvider).value ?? const <StockVM>[];
    final sync = ref.watch(syncStatusProvider).value;

    return ListView(
      padding: const EdgeInsets.all(SzSpace.s16),
      children: [
        const Text('Mój magazyn', style: SzText.headline),
        const SizedBox(height: SzSpace.s12),
        if (stock.isEmpty)
          const StateNotice(
            icon: Icons.inventory_2_outlined,
            text: 'Brak produktów w magazynie. Wpisz pierwszy stan w zakładce „Inwentaryzacja”.',
          )
        else ...[
          HqReachBanner(stock: stock, sync: sync),
          const SizedBox(height: SzSpace.s16),
          ...stock.map(
            (s) => Padding(
              padding: const EdgeInsets.only(bottom: SzSpace.s8),
              child: _StockCard(
                stock: s,
                qty: _pending[s.product] ?? s.qty,
                onMinus: () => _bump(s, -1),
                onPlus: () => _bump(s, 1),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Karta produktu: stan dużą liczbą z „− / +”, pod nią zarezerwowane i dostępne (liczby tabelaryczne),
/// wiek wpisu i stan dotarcia do sztabu (ikona i słowo).
class _StockCard extends StatelessWidget {
  const _StockCard({required this.stock, required this.qty, required this.onMinus, required this.onPlus});

  final StockVM stock;
  final int qty;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) {
    final available = qty - stock.reserved;
    final name = productLabel(stock.product);

    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(productIcon(stock.product), size: SzSize.icon, color: SzColors.textSecondary),
              const SizedBox(width: SzSpace.s12),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: name, style: SzText.title),
                      TextSpan(text: '  ${productUnit(stock.product)}', style: SzText.caption),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: SzSpace.s12),
          Row(
            children: [
              StockStepButton(icon: Icons.remove, tooltip: 'Odejmij 1: $name', onPressed: qty > 0 ? onMinus : null),
              Expanded(
                child: Semantics(
                  label: 'Stan $name: $qty',
                  child: ExcludeSemantics(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('$qty', style: SzText.display, textAlign: TextAlign.center),
                    ),
                  ),
                ),
              ),
              StockStepButton(icon: Icons.add, tooltip: 'Dodaj 1: $name', onPressed: onPlus),
            ],
          ),
          const SizedBox(height: SzSpace.s12),
          Wrap(
            spacing: SzSpace.s24,
            runSpacing: SzSpace.s8,
            children: [
              _StockFigure(label: 'Zarezerwowane', value: stock.reserved),
              _StockFigure(label: 'Dostępne', value: available, strong: true),
            ],
          ),
          const SizedBox(height: SzSpace.s12),
          StockReachLine(reached: stock.reachedHqAt != null),
          const SizedBox(height: SzSpace.s4),
          AgeTag.fromInfo(stock.info),
        ],
      ),
    );
  }
}

/// Liczba pod stanem: etykieta nad wartością (cyfry tabelaryczne). Główna ([strong]) jaśniejsza i grubsza.
class _StockFigure extends StatelessWidget {
  const _StockFigure({required this.label, required this.value, this.strong = false});

  final String label;
  final int value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label: $value',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: SzText.label),
          Text('$value', style: strong ? SzText.title : SzText.title.copyWith(color: SzColors.textSecondary)),
        ],
      ),
    );
  }
}

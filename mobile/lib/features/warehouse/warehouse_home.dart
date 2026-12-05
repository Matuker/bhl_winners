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
        if (stock.isNotEmpty) HqReachBanner(stock: stock, sync: sync),
        const SizedBox(height: SzSpace.s12),
        if (stock.isEmpty)
          const Text('Brak produktów w magazynie. Wpisz pierwszy stan w zakładce „Inwentaryzacja”.', style: SzText.body)
        else
          for (final s in stock) ...[
            _StockCard(
              stock: s,
              qty: _pending[s.product] ?? s.qty,
              onMinus: () => _bump(s, -1),
              onPlus: () => _bump(s, 1),
            ),
            const SizedBox(height: SzSpace.s8),
          ],
      ],
    );
  }
}

class _StockCard extends StatelessWidget {
  const _StockCard({required this.stock, required this.qty, required this.onMinus, required this.onPlus});

  final StockVM stock;
  final int qty;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) {
    final available = qty - stock.reserved;
    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(productIcon(stock.product), size: SzSize.icon),
              const SizedBox(width: SzSpace.s12),
              Expanded(child: Text(productLabel(stock.product), style: SzText.title)),
            ],
          ),
          Text(productUnit(stock.product), style: SzText.caption),
          const SizedBox(height: SzSpace.s12),
          Row(
            children: [
              StockStepButton(icon: Icons.remove, tooltip: 'Odejmij 1: ${productLabel(stock.product)}', onPressed: qty > 0 ? onMinus : null),
              Expanded(
                child: Semantics(
                  label: 'Stan ${productLabel(stock.product)}: $qty',
                  child: Text('$qty', style: SzText.display, textAlign: TextAlign.center),
                ),
              ),
              StockStepButton(icon: Icons.add, tooltip: 'Dodaj 1: ${productLabel(stock.product)}', onPressed: onPlus),
            ],
          ),
          const SizedBox(height: SzSpace.s12),
          Text('Zarezerwowane: ${stock.reserved}', style: SzText.body),
          Text('Dostępne: $available', style: SzText.bodyStrong),
          const SizedBox(height: SzSpace.s8),
          AgeTag.fromInfo(stock.info),
          if (stock.reachedHqAt == null)
            const Text('Czeka na łączność ze sztabem', style: SzText.caption),
        ],
      ),
    );
  }
}

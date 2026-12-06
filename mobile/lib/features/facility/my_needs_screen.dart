import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';
import 'choice_chips.dart';

/// Moje zgłoszenia (07 §6): oś stanu każdego zgłoszenia, odliczanie, „Potwierdź odbiór”.
class MyNeedsScreen extends ConsumerWidget {
  const MyNeedsScreen({super.key});

  static bool _active(NeedVM n) => n.state != NeedState.delivered && n.state != NeedState.superseded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final needs = ref.watch(myNeedsProvider).value ?? const <NeedVM>[];
    final active = needs.where(_active).toList();
    final done = needs.where((n) => !_active(n)).toList();

    return ListView(
      padding: const EdgeInsets.all(SzSpace.s16),
      children: [
        const Text('Moje zgłoszenia', style: SzText.headline),
        const SizedBox(height: SzSpace.s16),
        if (needs.isEmpty)
          const Text('Brak zgłoszeń. Dodaj pierwsze w zakładce „Zgłoś”.', style: SzText.body)
        else ...[
          for (final n in active) ...[_NeedCard(need: n), const SizedBox(height: SzSpace.s12)],
          if (done.isNotEmpty) ...[
            const SizedBox(height: SzSpace.s12),
            const Text('Zakończone', style: SzText.title),
            const SizedBox(height: SzSpace.s12),
            for (final n in done) ...[_NeedCard(need: n), const SizedBox(height: SzSpace.s12)],
          ],
        ],
      ],
    );
  }
}

class _NeedCard extends ConsumerStatefulWidget {
  const _NeedCard({required this.need});
  final NeedVM need;

  @override
  ConsumerState<_NeedCard> createState() => _NeedCardState();
}

class _NeedCardState extends ConsumerState<_NeedCard> {
  int? _newLasts;

  @override
  Widget build(BuildContext context) {
    final n = widget.need;
    final open = n.state != NeedState.delivered && n.state != NeedState.superseded;
    final canConfirm = n.orderId != null && n.state == NeedState.onTheWay;

    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(productIcon(n.product), size: SzSize.icon),
              const SizedBox(width: SzSpace.s12),
              Expanded(child: Text(productLabel(n.product), style: SzText.title)),
            ],
          ),
          const SizedBox(height: SzSpace.s4),
          Text('${n.qty} × ${productUnit(n.product)}', style: SzText.caption),
          const SizedBox(height: SzSpace.s12),
          Wrap(
            spacing: SzSpace.s16,
            runSpacing: SzSpace.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              UrgencyTag(urgency: n.urgency),
              if (n.lifeThreat)
                const Text('Zagrożenie życia', style: SzText.label),
            ],
          ),
          if (open) ...[
            const SizedBox(height: SzSpace.s12),
            const Text('Wystarczy jeszcze na', style: SzText.caption),
            const SizedBox(height: SzSpace.s4),
            Countdown(deadline: n.depletesAt, large: true),
          ],
          if (n.eta != null && open) _EtaLine(eta: n.eta!, asOf: n.etaAsOf),
          const SizedBox(height: SzSpace.s16),
          for (final s in n.steps) _StepRow(step: s),
          if (n.steps.isEmpty) AgeTag.fromInfo(n.info),
          if (canConfirm) ...[
            const SizedBox(height: SzSpace.s16),
            const Text('Po odbiorze wystarczy na (opcjonalnie)', style: SzText.caption),
            const SizedBox(height: SzSpace.s8),
            LastsChooser(selected: _newLasts, allowClear: true, onChanged: (m) => setState(() => _newLasts = m)),
            const SizedBox(height: SzSpace.s16),
            BigActionButton(
              label: 'Potwierdź odbiór',
              icon: Icons.inventory_2_outlined,
              onPressed: () => ref
                  .read(appRepositoryProvider)
                  .confirmDelivery(n.orderId!, qtyReceived: n.qty, lastsMin: _newLasts ?? 0),
            ),
          ],
        ],
      ),
    );
  }
}

/// „Dostawa ok. HH:mm” z dopiskiem o wieku pozycji pojazdu; po terminie „lada chwila” (bez odliczania).
class _EtaLine extends StatelessWidget {
  const _EtaLine({required this.eta, required this.asOf});
  final DateTime eta;
  final DateTime? asOf;

  @override
  Widget build(BuildContext context) {
    final t = DateTime.now();
    final late = !eta.isAfter(t);
    final hh = eta.hour.toString().padLeft(2, '0');
    final mm = eta.minute.toString().padLeft(2, '0');
    final age = asOf == null ? null : t.difference(asOf!).inMinutes;
    return Padding(
      padding: const EdgeInsets.only(top: SzSpace.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(late ? 'Dostawa lada chwila' : 'Dostawa ok. $hh:$mm', style: SzText.bodyStrong),
          if (age != null && age >= 1) Text('na podstawie pozycji sprzed $age min', style: SzText.caption),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.step});
  final NeedStepVM step;

  @override
  Widget build(BuildContext context) {
    final info = step.info;
    final reached = info != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: SzSpace.s12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            reached ? Icons.check_circle_outline : Icons.radio_button_unchecked,
            size: SzSize.icon,
            color: reached ? SzColors.positive : SzColors.textDim,
          ),
          const SizedBox(width: SzSpace.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.label,
                  style: SzText.bodyStrong.copyWith(color: reached ? SzColors.text : SzColors.textDim),
                ),
                if (reached) ...[
                  AgeTag.fromInfo(info),
                  Text(info.authorLabel, style: SzText.caption),
                ] else
                  const Text('oczekuje', style: SzText.caption),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

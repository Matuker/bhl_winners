import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';
import 'choice_chips.dart';
import 'need_labels.dart';

/// Moje zgłoszenia (07 §6): oś stanu każdego zgłoszenia, odliczanie, „Potwierdź odbiór”.
/// Zgłoszenia czekające na potwierdzenie odbioru są na górze; reszta w kolejności z repozytorium.
class MyNeedsScreen extends ConsumerWidget {
  const MyNeedsScreen({super.key});

  static bool _isActive(NeedVM n) => n.state != NeedState.delivered && n.state != NeedState.superseded;

  static bool _awaitsConfirmation(NeedVM n) => n.orderId != null && n.state == NeedState.onTheWay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final needs = ref.watch(myNeedsProvider).value ?? const <NeedVM>[];
    final active = needs.where(_isActive);
    final ordered = [...active.where(_awaitsConfirmation), ...active.where((n) => !_awaitsConfirmation(n))];
    final done = needs.where((n) => !_isActive(n)).toList();

    return ListView(
      padding: const EdgeInsets.all(SzSpace.s16),
      children: [
        Semantics(header: true, child: const Text('Moje zgłoszenia', style: SzText.headline)),
        const SizedBox(height: SzSpace.s16),
        if (needs.isEmpty)
          const Text('Brak zgłoszeń. Dodaj pierwsze w zakładce „Zgłoś”.', style: SzText.body)
        else ...[
          ...ordered.map(_buildCard),
          if (done.isNotEmpty) ...[const SectionHeader('Zakończone'), ...done.map(_buildCard)],
        ],
      ],
    );
  }

  static Widget _buildCard(NeedVM need) => Padding(
    padding: const EdgeInsets.only(bottom: SzSpace.s12),
    // Klucz po id: wybór „po odbiorze wystarczy na” zostaje przy swojej karcie, gdy lista się przestawi.
    child: _NeedCard(key: ValueKey(need.id), need: need, awaitsConfirmation: _awaitsConfirmation(need)),
  );
}

/// Karta zgłoszenia: co i ile, pilność, odliczanie do wyczerpania zapasu, „Potwierdź odbiór”
/// (gdy dostawa jest w drodze) i pionowa oś etapów z wiekiem i źródłem każdego kroku.
class _NeedCard extends ConsumerStatefulWidget {
  const _NeedCard({super.key, required this.need, required this.awaitsConfirmation});

  final NeedVM need;
  final bool awaitsConfirmation;

  @override
  ConsumerState<_NeedCard> createState() => _NeedCardState();
}

class _NeedCardState extends ConsumerState<_NeedCard> {
  int? _newLasts;

  void _changeNewLasts(int? minutes) => setState(() => _newLasts = minutes);

  void _confirmDelivery(int orderId) =>
      ref.read(appRepositoryProvider).confirmDelivery(orderId, qtyReceived: widget.need.qty, lastsMin: _newLasts ?? 0);

  @override
  Widget build(BuildContext context) {
    final n = widget.need;
    final orderId = n.orderId;
    final open = MyNeedsScreen._isActive(n);

    return Surface(
      tone: widget.awaitsConfirmation ? SurfaceTone.raised : SurfaceTone.base,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _NeedHeader(need: n),
          if (open) ...[
            const SizedBox(height: SzSpace.s16),
            const Text('Wystarczy jeszcze na', style: SzText.caption),
            const SizedBox(height: SzSpace.s4),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Countdown(deadline: n.depletesAt, large: true),
            ),
            if (n.eta case final eta?) _EtaLine(eta: eta, asOf: n.etaAsOf),
          ],
          if (widget.awaitsConfirmation && orderId != null) ...[
            const SizedBox(height: SzSpace.s16),
            const Text('Po odbiorze wystarczy na (opcjonalnie)', style: SzText.caption),
            const SizedBox(height: SzSpace.s8),
            LastsChooser(selected: _newLasts, allowClear: true, onChanged: _changeNewLasts),
            const SizedBox(height: SzSpace.s12),
            BigActionButton(
              label: 'Potwierdź odbiór',
              icon: Icons.inventory_2_outlined,
              onPressed: () => _confirmDelivery(orderId),
            ),
          ],
          const SizedBox(height: SzSpace.s24),
          if (n.steps.isEmpty) AgeTag.fromInfo(n.info) else _StepTimeline(steps: n.steps),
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
    final now = DateTime.now();
    final late = !eta.isAfter(now);
    final hh = eta.hour.toString().padLeft(2, '0');
    final mm = eta.minute.toString().padLeft(2, '0');
    final age = switch (asOf) {
      final at? => now.difference(at).inMinutes,
      null => null,
    };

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

/// Nagłówek karty: ikona i nazwa produktu, ilość w jednostkach ładunkowych, pilność.
class _NeedHeader extends StatelessWidget {
  const _NeedHeader({required this.need});

  final NeedVM need;

  /// Dopisek „Zagrożenie życia” w kolorze krytycznym, obok ikony.
  static final TextStyle _lifeThreatStyle = SzText.labelStrong.copyWith(color: SzColors.critical);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Icon(productIcon(need.product), size: SzSize.icon, color: SzColors.text),
          const SizedBox(width: SzSpace.s12),
          Expanded(child: Text(productLabel(need.product), style: SzText.title)),
        ],
      ),
      const SizedBox(height: SzSpace.s4),
      Text(needQtyLabel(need.product, need.qty), style: SzText.caption),
      const SizedBox(height: SzSpace.s8),
      Wrap(
        spacing: SzSpace.s16,
        runSpacing: SzSpace.s8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          UrgencyTag(urgency: need.urgency),
          if (need.lifeThreat)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.report_outlined, size: SzSize.iconSmall, color: SzColors.critical),
                const SizedBox(width: SzSpace.s4),
                Text('Zagrożenie życia', style: _lifeThreatStyle),
              ],
            ),
        ],
      ),
    ],
  );
}

/// Pionowa oś etapów zgłoszenia: kroki połączone linią. Stan kroku niesie ikona i słowo,
/// nie tylko kolor; ostatni osiągnięty krok ma dopisek „aktualny etap”.
class _StepTimeline extends StatelessWidget {
  const _StepTimeline({required this.steps});

  final List<NeedStepVM> steps;

  @override
  Widget build(BuildContext context) {
    final current = steps.lastIndexWhere((s) => s.info != null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: steps.indexed
          .map(
            (entry) => _StepRow(
              step: entry.$2,
              isCurrent: entry.$1 == current,
              next: entry.$1 + 1 < steps.length ? steps[entry.$1 + 1] : null,
            ),
          )
          .toList(),
    );
  }
}

/// Krok osi: znacznik z linią do następnego kroku i opis. Osiągnięty: „check”, wiek i źródło.
/// Oczekujący: pusty okrąg i słowo „oczekuje”.
class _StepRow extends StatelessWidget {
  const _StepRow({required this.step, required this.isCurrent, required this.next});

  final NeedStepVM step;
  final bool isCurrent;

  /// Następny krok osi; brak = ostatni krok (bez linii).
  final NeedStepVM? next;

  /// Grubość linii łączącej kroki.
  static const double _lineWidth = SzSize.borderSelected;

  static final TextStyle _pendingLabelStyle = SzText.body.copyWith(color: SzColors.textSecondary);
  static final TextStyle _pendingWordStyle = SzText.caption.copyWith(color: SzColors.textDim);
  static final TextStyle _currentWordStyle = SzText.labelStrong.copyWith(color: SzColors.accent);

  @override
  Widget build(BuildContext context) {
    final info = step.info;
    final next = this.next;
    final lineColor = next?.info != null ? SzColors.positive : SzColors.borderStrong;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: SzSize.icon,
            child: Column(
              children: [
                if (info != null)
                  const Icon(Icons.check_circle_outline, size: SzSize.icon, color: SzColors.positive)
                else
                  const Icon(Icons.radio_button_unchecked, size: SzSize.icon, color: SzColors.textDim),
                if (next != null) ...[
                  const SizedBox(height: SzSpace.s4),
                  Expanded(
                    child: SizedBox(
                      width: _lineWidth,
                      child: ColoredBox(color: lineColor),
                    ),
                  ),
                  const SizedBox(height: SzSpace.s4),
                ],
              ],
            ),
          ),
          const SizedBox(width: SzSpace.s12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: next == null ? 0 : SzSpace.s16),
              child: info == null
                  ? Wrap(
                      spacing: SzSpace.s8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(step.label, style: _pendingLabelStyle),
                        Text('oczekuje', style: _pendingWordStyle),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: SzSpace.s8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(step.label, style: SzText.bodyStrong),
                            if (isCurrent) Text('aktualny etap', style: _currentWordStyle),
                          ],
                        ),
                        const SizedBox(height: SzSpace.s4),
                        Wrap(
                          spacing: SzSpace.s4,
                          runSpacing: SzSpace.s4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            AgeTag.fromInfo(info),
                            Text('· ${info.authorLabel}', style: SzText.caption),
                          ],
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

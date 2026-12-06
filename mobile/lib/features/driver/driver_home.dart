// Kierowca: kolejka (ekran startowy). Treść bez Scaffold: powłoka dodaje pasek łączności,
// nagłówek roli i dolną nawigację. Ekran zna tylko kontrakty (przez providery) i widżety ui/.
// Hierarchia (decyzja D8): dopóki czeka propozycja, jej jasny przycisk jest jedyną główną akcją,
// a przycisk etapu w doku jest drugorzędny. Przy włączonej symulacji jazdy przycisk etapu działa
// dopiero na miejscu (stage_gate.dart).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';
import 'driver_task_details.dart';
import 'driver_widgets.dart';
import 'stage_gate.dart';

/// Kolejka kierowcy: propozycje sztabu (banery), bieżące zadanie, następne zadania i dok akcji
/// („Odebrano”/„Dostarczono”, „Zgłoś utrudnienie” z 5-sekundowym doprecyzowaniem rodzaju).
class DriverHome extends ConsumerStatefulWidget {
  const DriverHome({super.key});

  @override
  ConsumerState<DriverHome> createState() => _DriverHomeState();
}

class _DriverHomeState extends ConsumerState<DriverHome> {
  Timer? _followUpTimer;
  bool _followUp = false;

  /// Czas na opcjonalne doprecyzowanie rodzaju utrudnienia (07 §6).
  static const Duration _followUpFor = Duration(seconds: 5);

  /// Pełnoekranowe „Dostarczono” znika samo po tym czasie.
  static const Duration _deliveredFor = Duration(milliseconds: 1500);

  @override
  void dispose() {
    _followUpTimer?.cancel();
    super.dispose();
  }

  Future<void> _answer(ProposalVM p, bool accept) async {
    final repo = ref.read(appRepositoryProvider);
    final text = switch ((p.kind, accept)) {
      (ProposalKind.add, true) => 'Dodano do kolejki ${orderCode(p.orderId)}',
      (ProposalKind.add, false) => 'Odrzucono ${orderCode(p.orderId)}',
      (ProposalKind.cancel, true) => 'Usunięto z kolejki ${orderCode(p.orderId)}',
      (ProposalKind.cancel, false) => 'Zostawiono w kolejce ${orderCode(p.orderId)}',
    };
    showDriverToast(context, text);

    await repo.answerProposal(p.proposalId, accept);
  }

  Future<void> _progress(QueueItemVM item) async {
    final repo = ref.read(appRepositoryProvider);
    if (item.stage == QueueStage.confirmed) {
      showDriverToast(context, 'Odebrano ${orderCode(item.orderId)}');

      await repo.progress(item.orderId, Stage.pickedUp);
      return;
    }

    final future = repo.progress(item.orderId, Stage.delivered);
    FullScreenConfirmation.show(
      context,
      title: 'Dostarczono',
      detail: '${orderCode(item.orderId)} · ${item.to.name}',
      facts: ['${item.qty} × ${productLabel(item.product)} (${productUnit(item.product)})'],
      autoCloseAfter: _deliveredFor,
    );

    await future;
  }

  Future<void> _report() async {
    final repo = ref.read(appRepositoryProvider);
    _followUpTimer?.cancel();
    setState(() => _followUp = true);
    _followUpTimer = Timer(_followUpFor, () {
      if (mounted) setState(() => _followUp = false);
    });

    await repo.reportObstruction();
  }

  Future<void> _refine(ObstructionKind kind) async {
    _followUpTimer?.cancel();
    setState(() => _followUp = false);
    showDriverToast(context, 'Zgłoszono: ${obstructionKindLabel(kind).toLowerCase()}');

    await ref.read(appRepositoryProvider).reportObstruction(kind: kind);
  }

  @override
  Widget build(BuildContext context) {
    final queue = ref.watch(queueProvider).value ?? const <QueueItemVM>[];
    final proposals = ref.watch(proposalsProvider).value ?? const <ProposalVM>[];
    final hasPosition = ref.watch(myPositionProvider.select((p) => p.value != null));
    // Dokładną pozycję i trasę śledzimy tylko w symulacji jazdy: bez niej nie wpływają na przycisk etapu.
    final simulation = ref.watch(syncStatusProvider.select((s) => s.value?.driveSimulation ?? false));
    final position = simulation ? ref.watch(myPositionProvider).value : null;
    final route = simulation ? ref.watch(currentRouteProvider).value : null;

    final current = queue.firstOrNull;
    final next = queue.skip(1).toList();
    final gate = current == null
        ? null
        : stageGate(item: current, simulation: simulation, position: position, route: route);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(SzSpace.s16),
            children: [
              for (final p in proposals) ...[
                _ProposalBanner(proposal: p, onAnswer: (accept) => _answer(p, accept)),
                const SizedBox(height: SzSpace.s12),
              ],
              if (current == null)
                const StateNotice(icon: Icons.inbox_outlined, text: 'Brak zadań. Propozycje pojawią się tutaj.')
              else
                _CurrentTaskCard(item: current, onOpen: () => _openDetails(current.orderId)),
              if (next.isNotEmpty) ...[
                SectionHeader('Następne', trailing: Text('${next.length}', style: SzText.labelStrong)),
                for (final (i, item) in next.indexed) ...[
                  if (i > 0) const SizedBox(height: SzSpace.s8),
                  _NextTaskTile(item: item, onOpen: () => _openDetails(item.orderId)),
                ],
              ],
            ],
          ),
        ),
        _ActionDock(
          current: current,
          gate: gate,
          decisionPending: proposals.isNotEmpty,
          hasPosition: hasPosition,
          followUp: _followUp,
          onProgress: _progress,
          onReport: _report,
          onRefine: _refine,
        ),
      ],
    );
  }

  void _openDetails(int orderId) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DriverTaskDetails(orderId: orderId)));
  }
}

/// Dok akcji kolejki: komunikat o GPS, pasek doprecyzowania, przycisk etapu (64 dp) i „Zgłoś
/// utrudnienie” (56 dp, drugorzędny; główny tylko wtedy, gdy na ekranie nie ma innej akcji).
/// Zamknięta brama etapu ([gate]) wyłącza przycisk etapu i mówi, dokąd trzeba dojechać.
class _ActionDock extends StatelessWidget {
  const _ActionDock({
    required this.current,
    required this.gate,
    required this.decisionPending,
    required this.hasPosition,
    required this.followUp,
    required this.onProgress,
    required this.onReport,
    required this.onRefine,
  });

  final QueueItemVM? current;

  /// Brama przycisku etapu dla [current]; `null` bez bieżącego zadania.
  final StageGate? gate;

  /// Czeka propozycja: jej przycisk jest główny, więc etap staje się drugorzędny (D8).
  final bool decisionPending;
  final bool hasPosition;
  final bool followUp;
  final void Function(QueueItemVM item) onProgress;
  final VoidCallback onReport;
  final void Function(ObstructionKind kind) onRefine;

  @override
  Widget build(BuildContext context) {
    final current = this.current;
    final gate = this.gate;
    final stageOpen = gate == null || gate.open;
    final onReport = hasPosition ? this.onReport : null;
    final reportIsMain = current == null && !decisionPending;

    return DriverDock(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!hasPosition) ...[
            const StateNotice(
              icon: Icons.location_off_outlined,
              text: 'Brak pozycji GPS. Utrudnienie zgłosisz po ustaleniu pozycji.',
              color: SzColors.warning,
            ),
            const SizedBox(height: SzSpace.s12),
          ],
          if (followUp) ...[_ObstructionFollowUp(onPick: onRefine), const SizedBox(height: SzSpace.s12)],
          if (current != null) ...[
            if (gate != null && !stageOpen) ...[_ArrivalHint(gate: gate), const SizedBox(height: SzSpace.s8)],
            _StageButton(
              item: current,
              secondary: decisionPending,
              onPressed: stageOpen ? () => onProgress(current) : null,
            ),
            const SizedBox(height: SzSpace.s8),
          ],
          if (reportIsMain)
            BigActionButton(label: 'Zgłoś utrudnienie', icon: Icons.report_outlined, onPressed: onReport)
          else
            _CompactSecondaryButton(label: 'Zgłoś utrudnienie', icon: Icons.report_outlined, onPressed: onReport),
        ],
      ),
    );
  }
}

/// Podpowiedź nad wyłączonym przyciskiem etapu: dokąd dojechać i ile zostało w linii prostej.
class _ArrivalHint extends StatelessWidget {
  const _ArrivalHint({required this.gate});

  final StageGate gate;

  @override
  Widget build(BuildContext context) {
    final meters = gate.metersLeft;
    final left = meters == null ? '' : ' Jeszcze ${formatDistance(meters)}.';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.near_me_outlined, size: SzSize.iconSmall, color: SzColors.textSecondary),
        const SizedBox(width: SzSpace.s8),
        Expanded(
          child: Text('Dostępne po dojechaniu: ${gate.target.name}.$left', style: SzText.caption),
        ),
      ],
    );
  }
}

/// Przycisk etapu: „Odebrano” przed odbiorem, „Dostarczono” po nim. Wyłączony (`onPressed` null),
/// dopóki w symulacji jazdy kierowca nie dojedzie na miejsce.
class _StageButton extends StatelessWidget {
  const _StageButton({required this.item, required this.secondary, required this.onPressed});

  final QueueItemVM item;
  final bool secondary;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final pickUp = item.stage == QueueStage.confirmed;

    return BigActionButton(
      label: pickUp ? 'Odebrano' : 'Dostarczono',
      icon: pickUp ? Icons.inventory_2_outlined : Icons.task_alt_outlined,
      variant: secondary ? BigActionVariant.secondary : BigActionVariant.primary,
      onPressed: onPressed,
    );
  }
}

/// Drugorzędny przycisk doku o wysokości celu dotyku (56 dp), niższy od głównej akcji (64 dp).
/// Wygląd jak drugorzędny `BigActionButton`; przy większej skali tekstu rośnie zamiast ucinać etykietę.
class _CompactSecondaryButton extends StatelessWidget {
  const _CompactSecondaryButton({required this.label, required this.icon, required this.onPressed});

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final (Color foreground, Color border) = enabled
        ? (SzColors.text, SzColors.borderStrong)
        : (SzColors.textDim, SzColors.border);

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: SzSize.touch),
        child: Material(
          color: SzColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: SzRadius.normalAll,
            side: BorderSide(color: border, width: SzSize.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16, vertical: SzSpace.s8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: foreground, size: SzSize.iconSmall),
                  const SizedBox(width: SzSpace.s12),
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: SzText.bodyStrong.copyWith(color: foreground),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Baner propozycji sztabu: dodanie zadania albo prośba o anulowanie; uzasadnienie w osobnej linii.
class _ProposalBanner extends StatelessWidget {
  const _ProposalBanner({required this.proposal, required this.onAnswer});

  final ProposalVM proposal;
  final void Function(bool accept) onAnswer;

  @override
  Widget build(BuildContext context) {
    final p = proposal;
    final isCancel = p.kind == ProposalKind.cancel;

    return DecisionBanner(
      icon: isCancel ? Icons.cancel_outlined : Icons.add_task_outlined,
      title: isCancel ? 'Sztab prosi o anulowanie ${orderCode(p.orderId)}' : 'Propozycja ${orderCode(p.orderId)}',
      detail: '${p.qty} × ${productLabel(p.product)} · ${p.from.name} → ${p.to.name}',
      why: p.why,
      info: p.info,
      positiveLabel: isCancel ? 'Usuń z kolejki' : 'Przyjmij',
      negativeLabel: isCancel ? 'Zostaw' : 'Odrzuć',
      onPositive: () => onAnswer(true),
      onNegative: () => onAnswer(false),
    );
  }
}

/// Karta bieżącego zadania: ładunek, odliczanie do terminu jako liczba kluczowa, oś Skąd → Dokąd,
/// kontakt i wiek informacji. Dotknięcie otwiera szczegóły.
class _CurrentTaskCard extends StatelessWidget {
  const _CurrentTaskCard({required this.item, required this.onOpen});

  final QueueItemVM item;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final pickedUp = item.stage == QueueStage.pickedUp;

    return Semantics(
      button: true,
      label: 'Szczegóły zadania ${orderCode(item.orderId)}',
      child: Material(
        color: SzColors.surface,
        borderRadius: SzRadius.normalAll,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.all(SzSpace.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Bieżące · ${orderCode(item.orderId)}', style: SzText.sectionLabel)),
                    UrgencyTag(urgency: item.urgency),
                    const SizedBox(width: SzSpace.s4),
                    const Icon(Icons.chevron_right, size: SzSize.iconSmall, color: SzColors.textSecondary),
                  ],
                ),
                const SizedBox(height: SzSpace.s12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(productIcon(item.product), size: SzSize.iconLarge, color: SzColors.textSecondary),
                    const SizedBox(width: SzSpace.s12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${item.qty} × ${productLabel(item.product)}', style: SzText.headline),
                          Text(productUnit(item.product), style: SzText.caption),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: SzSpace.s16),
                Text('Do terminu', style: SzText.caption),
                const SizedBox(height: SzSpace.s4),
                Countdown(deadline: item.deadline, extraLarge: true),
                const SizedBox(height: SzSpace.s16),
                _RouteAxis(from: item.from.name, to: item.to.name, pickedUp: pickedUp),
                if (item.contact.isNotEmpty) ...[
                  const SizedBox(height: SzSpace.s12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.call_outlined, size: SzSize.iconSmall, color: SzColors.textSecondary),
                      const SizedBox(width: SzSpace.s12),
                      Expanded(child: Text(item.contact, style: SzText.body)),
                    ],
                  ),
                ],
                if (item.cancelProposalId != null) ...[const SizedBox(height: SzSpace.s12), const _CancelRequestNote()],
                const SizedBox(height: SzSpace.s12),
                AgeTag.fromInfo(item.info),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Oś trasy zadania: odbiór i cel połączone linią. Po odbiorze pierwszy przystanek jest odhaczony
/// (ikona i dopisek, nie tylko kolor).
class _RouteAxis extends StatelessWidget {
  const _RouteAxis({required this.from, required this.to, required this.pickedUp});

  final String from;
  final String to;
  final bool pickedUp;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AxisStop(
          icon: pickedUp ? Icons.check_circle_outline : Icons.inventory_2_outlined,
          iconColor: pickedUp ? SzColors.positive : SzColors.text,
          label: pickedUp ? 'Skąd · odebrano' : 'Skąd',
          name: from,
          done: pickedUp,
          hasNext: true,
        ),
        _AxisStop(icon: Icons.flag_outlined, iconColor: SzColors.text, label: 'Dokąd', name: to),
      ],
    );
  }
}

/// Przystanek na osi: ikona w kolumnie z linią do następnego przystanku, etykieta i nazwa miejsca.
class _AxisStop extends StatelessWidget {
  const _AxisStop({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.name,
    this.done = false,
    this.hasNext = false,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String name;

  /// Przystanek zaliczony: nazwa przygaszona.
  final bool done;

  /// Linia łącząca z następnym przystankiem.
  final bool hasNext;

  /// Grubość linii osi.
  static const double _lineWidth = 2;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: SzSize.iconLarge,
            child: Column(
              children: [
                Icon(icon, size: SzSize.iconSmall, color: iconColor),
                if (hasNext)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: SzSpace.s4),
                      child: Container(width: _lineWidth, color: SzColors.borderStrong),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: SzSpace.s12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: hasNext ? SzSpace.s12 : 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: SzText.caption),
                  Text(name, style: SzText.bodyStrong.copyWith(color: done ? SzColors.textSecondary : SzColors.text)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Dopisek na karcie zadania, o które sztab prosi anulowanie (decyzja jest w banerze u góry).
class _CancelRequestNote extends StatelessWidget {
  const _CancelRequestNote();

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.warning_amber_outlined, size: SzSize.iconSmall, color: SzColors.warning),
        const SizedBox(width: SzSpace.s8),
        Expanded(
          child: Text('Sztab prosi o anulowanie', style: SzText.labelStrong.copyWith(color: SzColors.warning)),
        ),
      ],
    );
  }
}

/// Następne zadanie w kolejce: kod i ładunek, trasa, odliczanie; dotknięcie otwiera szczegóły.
class _NextTaskTile extends StatelessWidget {
  const _NextTaskTile({required this.item, required this.onOpen});

  final QueueItemVM item;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Szczegóły zadania ${orderCode(item.orderId)}',
      child: Material(
        color: SzColors.surface,
        borderRadius: SzRadius.normalAll,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: SzSize.touch),
            child: Padding(
              padding: const EdgeInsets.all(SzSpace.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${orderCode(item.orderId)} · ${item.qty} × ${productLabel(item.product)}',
                          style: SzText.bodyStrong,
                        ),
                      ),
                      UrgencyTag(urgency: item.urgency),
                    ],
                  ),
                  const SizedBox(height: SzSpace.s4),
                  Text('${item.from.name} → ${item.to.name}', style: SzText.body),
                  const SizedBox(height: SzSpace.s8),
                  Countdown(deadline: item.deadline),
                  if (item.cancelProposalId != null) ...[
                    const SizedBox(height: SzSpace.s8),
                    const _CancelRequestNote(),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pasek przez 5 s po zgłoszeniu: opcjonalne doprecyzowanie rodzaju (siatka 2 × 2).
class _ObstructionFollowUp extends StatelessWidget {
  const _ObstructionFollowUp({required this.onPick});

  final void Function(ObstructionKind kind) onPick;

  static const _kinds = <(ObstructionKind, String)>[
    (ObstructionKind.flooded, 'Zalane'),
    (ObstructionKind.bridgeOut, 'Most'),
    (ObstructionKind.accident, 'Wypadek'),
    (ObstructionKind.debris, 'Gruz'),
  ];

  @override
  Widget build(BuildContext context) {
    return Surface(
      tone: SurfaceTone.raised,
      borderColor: SzColors.accent,
      padding: const EdgeInsets.all(SzSpace.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Zgłoszono: nieprzejezdne. Doprecyzuj rodzaj:', style: SzText.bodyStrong),
          for (var row = 0; row < _kinds.length; row += 2) ...[
            const SizedBox(height: SzSpace.s8),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, (kind, label)) in _kinds.skip(row).take(2).indexed) ...[
                    if (i > 0) const SizedBox(width: SzSpace.s8),
                    Expanded(
                      child: ChoiceButton(label: label, onPressed: () => onPick(kind)),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

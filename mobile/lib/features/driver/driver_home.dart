// Kierowca: kolejka (ekran startowy). Treść bez Scaffold: powłoka dodaje pasek łączności,
// nagłówek roli i dolną nawigację. Ekran zna tylko kontrakty (przez providery) i widżety ui/.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';
import 'driver_task_details.dart';
import 'driver_widgets.dart';

class DriverHome extends ConsumerStatefulWidget {
  const DriverHome({super.key});

  @override
  ConsumerState<DriverHome> createState() => _DriverHomeState();
}

class _DriverHomeState extends ConsumerState<DriverHome> {
  Timer? _followUpTimer;
  bool _followUp = false;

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
    } else {
      final future = repo.progress(item.orderId, Stage.delivered);
      FullScreenConfirmation.show(
        context,
        title: 'Dostarczono',
        detail: '${orderCode(item.orderId)} · ${item.to.name}',
        autoCloseAfter: const Duration(milliseconds: 1500),
      );
      await future;
    }
  }

  Future<void> _report() async {
    final repo = ref.read(appRepositoryProvider);
    _followUpTimer?.cancel();
    setState(() => _followUp = true);
    _followUpTimer = Timer(const Duration(seconds: 5), () {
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
    final hasPosition = ref.watch(myPositionProvider).value != null;

    final current = queue.isEmpty ? null : queue.first;
    final next = queue.length > 1 ? queue.sublist(1) : const <QueueItemVM>[];

    return Column(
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
                const StateNotice(
                  icon: Icons.inbox_outlined,
                  text: 'Brak zadań. Propozycje pojawią się tutaj.',
                )
              else ...[
                _CurrentTaskCard(item: current, onOpen: () => _openDetails(current.orderId)),
                if (next.isNotEmpty) ...[
                  const SectionHeader('Następne'),
                  for (final item in next) ...[
                    _NextTaskTile(item: item, onOpen: () => _openDetails(item.orderId)),
                    const SizedBox(height: SzSpace.s8),
                  ],
                ],
              ],
            ],
          ),
        ),
        DecoratedBox(
          decoration: const BoxDecoration(
            color: SzColors.background,
            border: Border(top: BorderSide(color: SzColors.border, width: SzSize.border)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(SzSpace.s16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!hasPosition) ...[
                  const StateNotice(
                    icon: Icons.location_off_outlined,
                    text: 'Brak pozycji GPS. Utrudnienie zgłosisz po ustaleniu pozycji.',
                    color: SzColors.warning,
                  ),
                  const SizedBox(height: SzSpace.s12),
                ],
                if (_followUp) ...[
                  _ObstructionFollowUp(onPick: _refine),
                  const SizedBox(height: SzSpace.s12),
                ],
                if (current != null) ...[
                  BigActionButton(
                    label: current.stage == QueueStage.confirmed ? 'Odebrano' : 'Dostarczono',
                    icon: current.stage == QueueStage.confirmed
                        ? Icons.inventory_2_outlined
                        : Icons.task_alt_outlined,
                    onPressed: () => _progress(current),
                  ),
                  const SizedBox(height: SzSpace.s8),
                ],
                BigActionButton(
                  label: 'Zgłoś utrudnienie',
                  icon: Icons.report_outlined,
                  variant: current == null ? BigActionVariant.primary : BigActionVariant.secondary,
                  onPressed: hasPosition ? _report : null,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _openDetails(int orderId) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => DriverTaskDetails(orderId: orderId)),
    );
  }
}

class _ProposalBanner extends StatelessWidget {
  const _ProposalBanner({required this.proposal, required this.onAnswer});

  final ProposalVM proposal;
  final void Function(bool accept) onAnswer;

  @override
  Widget build(BuildContext context) {
    final p = proposal;
    final isCancel = p.kind == ProposalKind.cancel;
    final what = '${p.qty} × ${productLabel(p.product)} · ${p.from.name} → ${p.to.name}';
    return DecisionBanner(
      icon: isCancel ? Icons.cancel_outlined : Icons.add_task_outlined,
      title: isCancel ? 'Sztab prosi o anulowanie ${orderCode(p.orderId)}' : 'Propozycja ${orderCode(p.orderId)}',
      detail: p.why.isEmpty ? what : '$what\n${p.why}',
      info: p.info,
      positiveLabel: isCancel ? 'Usuń z kolejki' : 'Przyjmij',
      negativeLabel: isCancel ? 'Zostaw' : 'Odrzuć',
      onPositive: () => onAnswer(true),
      onNegative: () => onAnswer(false),
    );
  }
}

class _CurrentTaskCard extends StatelessWidget {
  const _CurrentTaskCard({required this.item, required this.onOpen});

  final QueueItemVM item;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final picked = item.stage == QueueStage.pickedUp;
    return Semantics(
      button: true,
      label: 'Szczegóły zadania ${orderCode(item.orderId)}',
      child: InkWell(
        onTap: onOpen,
        borderRadius: SzRadius.normalAll,
        child: Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Bieżące · ${orderCode(item.orderId)}', style: SzText.label)),
                  UrgencyTag(urgency: item.urgency),
                ],
              ),
              const SizedBox(height: SzSpace.s8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(productIcon(item.product), size: SzSize.icon, color: SzColors.textSecondary),
                  const SizedBox(width: SzSpace.s12),
                  Expanded(
                    child: Text(
                      '${item.qty} × ${productLabel(item.product)}',
                      style: SzText.headline,
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: SzSize.icon + SzSpace.s12),
                child: Text(productUnit(item.product), style: SzText.caption),
              ),
              const SizedBox(height: SzSpace.s16),
              _Place(label: 'Skąd', name: item.from.name, done: picked),
              const SizedBox(height: SzSpace.s8),
              _Place(label: 'Dokąd', name: item.to.name),
              const SizedBox(height: SzSpace.s16),
              Text('Termin', style: SzText.caption),
              const SizedBox(height: SzSpace.s4),
              Countdown(deadline: item.deadline, large: true),
              if (item.contact.isNotEmpty) ...[
                const SizedBox(height: SzSpace.s16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.call_outlined, size: SzSize.icon, color: SzColors.textSecondary),
                    const SizedBox(width: SzSpace.s12),
                    Expanded(child: Text(item.contact, style: SzText.body)),
                  ],
                ),
              ],
              if (item.cancelProposalId != null) ...[
                const SizedBox(height: SzSpace.s12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.warning_amber_outlined, size: 20, color: SzColors.warning),
                    const SizedBox(width: SzSpace.s8),
                    Expanded(
                      child: Text(
                        'Sztab prosi o anulowanie',
                        style: SzText.bodyStrong.copyWith(color: SzColors.warning),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: SzSpace.s12),
              AgeTag.fromInfo(item.info),
            ],
          ),
        ),
      ),
    );
  }
}

class _Place extends StatelessWidget {
  const _Place({required this.label, required this.name, this.done = false});

  final String label;
  final String name;
  final bool done;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(done ? '$label · odebrano' : label, style: SzText.caption),
        Text(name, style: SzText.bodyStrong),
      ],
    );
  }
}

class _NextTaskTile extends StatelessWidget {
  const _NextTaskTile({required this.item, required this.onOpen});

  final QueueItemVM item;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Szczegóły zadania ${orderCode(item.orderId)}',
      child: InkWell(
        onTap: onOpen,
        borderRadius: SzRadius.normalAll,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: SzSize.touch),
          child: Surface(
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
                  Text(
                    'Sztab prosi o anulowanie',
                    style: SzText.label.copyWith(color: SzColors.warning),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pasek przez 5 s po zgłoszeniu: opcjonalne doprecyzowanie rodzaju.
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
      borderColor: SzColors.accent,
      padding: const EdgeInsets.all(SzSpace.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Zgłoszono: nieprzejezdne. Doprecyzuj rodzaj:', style: SzText.bodyStrong),
          const SizedBox(height: SzSpace.s8),
          Wrap(
            spacing: SzSpace.s8,
            runSpacing: SzSpace.s8,
            children: [
              for (final (kind, label) in _kinds)
                SizedBox(
                  width: 120,
                  child: ChoiceButton(label: label, onPressed: () => onPick(kind)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

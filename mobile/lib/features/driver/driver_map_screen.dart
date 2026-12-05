// Kierowca: mapa. Cała logika (baner objazdu, pytanie „Nadal nieprzejezdne?”, lista utrudnień,
// podsumowanie trasy) działa na komponencie mapy `SztafetaMap` (lib/map/).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';
import '../../map/sztafeta_map.dart' show SztafetaMap;
import 'driver_widgets.dart';
import 'reroute/reroute_decision.dart';

/// Promień, w którym kierowca dostaje pytanie o potwierdzenie utrudnienia (06 §4).
const double kConfirmRadiusM = 150;

class DriverMapScreen extends ConsumerWidget {
  const DriverMapScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(appRepositoryProvider);
    final route = ref.watch(currentRouteProvider).value;
    final reroute = ref.watch(rerouteProposalProvider).value;
    final obstructions = ref.watch(obstructionsProvider).value ?? const <ObstructionVM>[];
    final position = ref.watch(myPositionProvider).value;
    final queue = ref.watch(queueProvider).value ?? const <QueueItemVM>[];
    final sites = ref.watch(sitesProvider).value ?? const <SiteVM>[];
    final graph = ref.watch(roadGraphProvider);

    final current = queue.isEmpty ? null : queue.first;
    final question = _nearestToConfirm(obstructions, position);

    // Decyzje oczekujące na dotknięcie. Pierwsza przypięta na dole, kolejne w liście.
    final decisions = <Widget>[
      if (reroute != null)
        RerouteDecision(
          reroute: reroute,
          onAnswer: (accept) {
            showDriverToast(context, accept ? 'Jedziesz objazdem' : 'Zostajesz na trasie');
            repo.answerReroute(accept);
          },
        ),
      if (question != null)
        _QuestionDecision(
          obstruction: question,
          onAnswer: (passable) {
            showDriverToast(context, 'Zapisane');
            repo.voteObstruction(question.edgeId, passable: passable);
          },
        ),
    ];

    final sorted = [...obstructions];
    if (position != null) {
      sorted.sort((a, b) => distanceMeters(position, a.pos).compareTo(distanceMeters(position, b.pos)));
    }

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(SzSpace.s16),
            children: [
              SizedBox(
                height: 220,
                child: graph == null
                    ? const StateNotice(
                        icon: Icons.map_outlined,
                        text: 'Mapa offline niedostępna: brak grafu drogowego w aplikacji.',
                        color: SzColors.warning,
                      )
                    : ClipRRect(
                        borderRadius: SzRadius.normalAll,
                        child: SztafetaMap(
                          graph: graph,
                          // Przy propozycji objazdu stara trasa zostaje pod kreską objazdu.
                          currentRoute: reroute?.oldRoute ?? route,
                          proposedRoute: reroute?.newRoute,
                          myPosition: position,
                          obstructions: obstructions,
                          sites: [
                            for (final s in sites)
                              if (current != null && (s.id == current.from.id || s.id == current.to.id)) s,
                          ],
                        ),
                      ),
              ),
              const SizedBox(height: SzSpace.s12),
              if (position == null) ...[
                const StateNotice(
                  icon: Icons.location_off_outlined,
                  text: 'Brak pozycji GPS. Mapa pokazuje trasę bez Twojej pozycji.',
                  color: SzColors.warning,
                ),
                const SizedBox(height: SzSpace.s12),
              ],
              if (route == null)
                StateNotice(
                  icon: Icons.route_outlined,
                  text: current == null
                      ? 'Brak bieżącego zadania, więc brak trasy.'
                      : 'Brak przejazdu — skontaktuj się ze spedytorem',
                  color: current == null ? SzColors.textSecondary : SzColors.critical,
                )
              else
                _RouteSummary(route: route),
              for (final extra in decisions.skip(1)) ...[
                const SizedBox(height: SzSpace.s12),
                extra,
              ],
              SectionHeader('Utrudnienia', trailing: Text('${obstructions.length}', style: SzText.number)),
              if (sorted.isEmpty)
                const StateNotice(icon: Icons.check_circle_outline, text: 'Brak zgłoszonych utrudnień.')
              else
                for (final o in sorted) ...[
                  _ObstructionTile(obstruction: o, position: position),
                  const SizedBox(height: SzSpace.s8),
                ],
            ],
          ),
        ),
        if (decisions.isNotEmpty)
          DecisionDock(child: decisions.first),
      ],
    );
  }

  /// Najbliższe utrudnienie w promieniu 150 m, którego kierowca jeszcze nie ocenił.
  static ObstructionVM? _nearestToConfirm(List<ObstructionVM> all, GeoPoint? position) {
    if (position == null) return null;
    ObstructionVM? best;
    var bestD = kConfirmRadiusM;
    for (final o in all) {
      if (o.myVote != null) continue;
      final d = distanceMeters(position, o.pos);
      if (d <= bestD) {
        best = o;
        bestD = d;
      }
    }
    return best;
  }
}

/// Przypięty do dołu ekranu pas z decyzją.
class DecisionDock extends StatelessWidget {
  const DecisionDock({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: SzColors.background,
        border: Border(top: BorderSide(color: SzColors.border, width: SzSize.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(SzSpace.s16),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
          child: SingleChildScrollView(child: child),
        ),
      ),
    );
  }
}

class _QuestionDecision extends StatelessWidget {
  const _QuestionDecision({required this.obstruction, required this.onAnswer});

  final ObstructionVM obstruction;
  final void Function(bool passable) onAnswer;

  @override
  Widget build(BuildContext context) {
    final o = obstruction;
    return DecisionBanner(
      icon: obstructionKindIcon(o.kind),
      title: 'Nadal nieprzejezdne?',
      detail: '${obstructionKindLabel(o.kind)} — jesteś w pobliżu.',
      info: o.info,
      positiveLabel: 'Tak, nieprzejezdne',
      negativeLabel: 'Przejezdne',
      onPositive: () => onAnswer(false),
      onNegative: () => onAnswer(true),
    );
  }
}

class _RouteSummary extends StatelessWidget {
  const _RouteSummary({required this.route});

  final RouteVM route;

  @override
  Widget build(BuildContext context) {
    return Surface(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Czas przejazdu', style: SzText.caption),
                Text(formatDuration(route.seconds), style: SzText.number),
              ],
            ),
          ),
          const SizedBox(width: SzSpace.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Odległość', style: SzText.caption),
                Text(formatDistance(route.meters), style: SzText.number),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ObstructionTile extends StatelessWidget {
  const _ObstructionTile({required this.obstruction, required this.position});

  final ObstructionVM obstruction;
  final GeoPoint? position;

  @override
  Widget build(BuildContext context) {
    final o = obstruction;
    final dist = position == null ? null : distanceMeters(position!, o.pos).round();
    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(obstructionKindIcon(o.kind), size: SzSize.icon, color: SzColors.text),
              const SizedBox(width: SzSpace.s12),
              Expanded(child: Text(obstructionKindLabel(o.kind), style: SzText.bodyStrong)),
              if (dist != null) Text(formatDistance(dist), style: SzText.label),
            ],
          ),
          const SizedBox(height: SzSpace.s8),
          CredibilityBar(level: o.level, confirmations: o.confirmations),
          const SizedBox(height: SzSpace.s8),
          AgeTag.fromInfo(o.info),
          if (o.blocksRouting) ...[
            const SizedBox(height: SzSpace.s8),
            Row(
              children: [
                const Icon(Icons.block_outlined, size: 18, color: SzColors.critical),
                const SizedBox(width: SzSpace.s8),
                Expanded(child: Text('Blokuje trasy', style: SzText.label.copyWith(color: SzColors.critical))),
              ],
            ),
          ],
          if (o.myVote != null) ...[
            const SizedBox(height: SzSpace.s4),
            Text(
              o.myVote! ? 'Twoja ocena: nieprzejezdne' : 'Twoja ocena: przejezdne',
              style: SzText.caption,
            ),
          ],
        ],
      ),
    );
  }
}

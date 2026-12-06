// Kierowca: mapa na całą wysokość (docs/plan-ui-mobile.md §3.3, decyzja D12). Nad mapą leżą
// nieprzezroczyste płytki: u góry podsumowanie trasy i komunikaty stanu, u dołu „Utrudnienia: N”
// (otwiera arkusz z listą) i dok z decyzją (objazd, „Nadal nieprzejezdne?”). Dok przykrywa mapę,
// a nie ją ściska, więc mapa pod nim się nie przesuwa. Bez grafu drogowego zamiast mapy jest lista.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../map/sztafeta_map.dart' show SztafetaMap;
import '../../ui/ui.dart';
import 'driver_widgets.dart';
import 'reroute/reroute_decision.dart';

/// Promień, w którym kierowca dostaje pytanie o potwierdzenie utrudnienia (06 §4).
const double kConfirmRadiusM = 150;

/// Utrudnienie w pobliżu, którego kierowca jeszcze nie ocenił, i odległość do niego.
typedef NearbyObstruction = ({ObstructionVM obstruction, int meters});

/// Najbliższe utrudnienie w promieniu [kConfirmRadiusM], którego kierowca jeszcze nie ocenił.
NearbyObstruction? findObstructionToConfirm(List<ObstructionVM> all, GeoPoint? position) {
  if (position == null) return null;

  NearbyObstruction? best;
  for (final o in all) {
    if (o.myVote != null) continue;

    final meters = distanceMeters(position, o.pos).round();
    if (meters <= kConfirmRadiusM && (best == null || meters < best.meters)) best = (obstruction: o, meters: meters);
  }

  return best;
}

/// Utrudnienia od najbliższego; bez pozycji w kolejności zgłoszeń.
List<ObstructionVM> sortByDistance(List<ObstructionVM> all, GeoPoint? position) {
  if (position == null) return all;

  return [...all]..sort((a, b) => distanceMeters(position, a.pos).compareTo(distanceMeters(position, b.pos)));
}

/// Arkusz z listą utrudnień (od najbliższego). Lista czyta dane sama, więc odświeża się na żywo.
Future<void> showObstructionSheet(BuildContext context) =>
    showModalBottomSheet<void>(context: context, builder: (_) => const _ObstructionSheet());

/// Ekran mapy kierowcy: trasa, objazd, utrudnienia i decyzje w doku.
class DriverMapScreen extends ConsumerWidget {
  const DriverMapScreen({super.key});

  /// Dok decyzji zajmuje najwyżej tę część wysokości ekranu (wyżej przewija treść).
  static const double _dockMaxShare = 0.75;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final route = ref.watch(currentRouteProvider).value;
    final rerouteAsync = ref.watch(rerouteProposalProvider);
    final obstructionsAsync = ref.watch(obstructionsProvider);
    final reroute = rerouteAsync.value;
    final obstructions = obstructionsAsync.value ?? const <ObstructionVM>[];
    final position = ref.watch(myPositionProvider).value;
    final current = ref.watch(queueProvider.select((q) => q.value?.firstOrNull));
    final graph = ref.watch(roadGraphProvider);
    final sites = ref.watch(sitesProvider).value ?? const <SiteVM>[];

    final nearby = findObstructionToConfirm(obstructions, position);
    // Dane decyzji już wczytane: dopiero wtedy pojawienie się decyzji jest zmianą wartą ruchu.
    final decisionsLoaded = rerouteAsync.hasValue && obstructionsAsync.hasValue;
    final taskEnds = current == null ? const <SiteVM>[] : sites.where((s) => _isTaskEnd(s, current)).toList();

    // Decyzje oczekujące na dotknięcie, w kolejności ważności; wszystkie w doku.
    final decisions = <Widget>[
      if (reroute != null)
        RerouteDecision(reroute: reroute, onAnswer: (accept) => _answerReroute(context, ref, accept)),
      if (nearby != null)
        _QuestionDecision(nearby: nearby, onAnswer: (passable) => _vote(context, ref, nearby, passable)),
    ];

    // Komunikaty stanu od najpoważniejszego: brak przejazdu, brak pozycji, brak mapy.
    final notices = <Widget>[
      if (position != null && route == null && current != null)
        const _MapNotice(
          icon: Icons.route_outlined,
          text: 'Brak przejazdu — skontaktuj się ze spedytorem',
          color: SzColors.critical,
        ),
      if (position == null)
        const _MapNotice(
          icon: Icons.location_off_outlined,
          text: 'Brak pozycji GPS. Mapa pokazuje trasę bez Twojej pozycji.',
          color: SzColors.warning,
        ),
      if (graph == null)
        const _MapNotice(
          icon: Icons.map_outlined,
          text: 'Mapa offline niedostępna: brak grafu drogowego w aplikacji.',
          color: SzColors.warning,
        ),
      if (position != null && route == null && current == null)
        const _MapNotice(icon: Icons.route_outlined, text: 'Brak bieżącego zadania, więc brak trasy.'),
    ];

    return LayoutBuilder(
      builder: (context, constraints) => graph == null
          ? _ListLayout(
              route: route,
              notices: notices,
              decisions: decisions,
              decisionsLoaded: decisionsLoaded,
              dockMaxHeight: constraints.maxHeight * _dockMaxShare,
            )
          : Stack(
              children: [
                Positioned.fill(
                  child: SztafetaMap(
                    graph: graph,
                    currentRoute: route,
                    proposedRoute: reroute?.newRoute,
                    myPosition: position,
                    obstructions: obstructions,
                    sites: taskEnds,
                    onObstructionTap: (_) => showObstructionSheet(context),
                    fitPadding: _MapOverlay.fitPadding(height: constraints.maxHeight, dockShown: decisions.isNotEmpty),
                  ),
                ),
                Positioned.fill(
                  child: _MapOverlay(
                    route: route,
                    notices: notices,
                    obstructionCount: obstructions.length,
                    blockingCount: obstructions.where((o) => o.blocksRouting).length,
                    decisions: decisions,
                    decisionsLoaded: decisionsLoaded,
                    dockMaxHeight: constraints.maxHeight * _dockMaxShare,
                  ),
                ),
              ],
            ),
    );
  }

  static bool _isTaskEnd(SiteVM site, QueueItemVM task) => site.id == task.from.id || site.id == task.to.id;

  void _answerReroute(BuildContext context, WidgetRef ref, bool accept) {
    showDriverToast(context, accept ? 'Jedziesz objazdem' : 'Zostajesz na trasie');
    ref.read(appRepositoryProvider).answerReroute(accept);
  }

  void _vote(BuildContext context, WidgetRef ref, NearbyObstruction nearby, bool passable) {
    showDriverToast(context, 'Zapisane');
    ref.read(appRepositoryProvider).voteObstruction(nearby.obstruction.edgeId, passable: passable);
  }
}

/// Warstwa sterowania nad mapą: u góry podsumowanie trasy i komunikaty, u dołu płytka utrudnień
/// i dok decyzji. Puste miejsca przepuszczają gesty do mapy.
class _MapOverlay extends StatelessWidget {
  const _MapOverlay({
    required this.route,
    required this.notices,
    required this.obstructionCount,
    required this.blockingCount,
    required this.decisions,
    required this.decisionsLoaded,
    required this.dockMaxHeight,
  });

  final RouteVM? route;
  final List<Widget> notices;
  final int obstructionCount;
  final int blockingCount;
  final List<Widget> decisions;
  final bool decisionsLoaded;
  final double dockMaxHeight;

  /// Wysokość pasa płytek u góry i u dołu (płytka 56 dp z marginesami).
  static const double _plateBand = SzSize.touch + 2 * SzSpace.s12;

  /// Typowy udział doku z banerem objazdu w wysokości mapy (411×891 dp, skala 1,0: ok. 40%).
  static const double _dockShare = 0.45;

  /// Kadr trasy omija płytki i dok: trasa nie chowa się pod sterowaniem, a mapa nie przesuwa się,
  /// gdy dok znika po decyzji.
  static EdgeInsets fitPadding({required double height, required bool dockShown}) => EdgeInsets.fromLTRB(
    SzSpace.s32,
    _plateBand + SzSpace.s16,
    SzSpace.s32,
    _plateBand + SzSpace.s16 + (dockShown ? height * _dockShare : 0),
  );

  @override
  Widget build(BuildContext context) {
    final route = this.route;

    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.all(SzSpace.s12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (route != null) _RouteSummaryPlate(route: route),
                for (final notice in notices) ...[const SizedBox(height: SzSpace.s8), notice],
              ],
            ),
          ),
        ),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Padding(
              padding: const EdgeInsets.all(SzSpace.s12),
              child: _ObstructionsPlate(
                count: obstructionCount,
                blocking: blockingCount,
                onTap: () => showObstructionSheet(context),
              ),
            ),
            _AnimatedDock(maxHeight: dockMaxHeight, decisions: decisions, loaded: decisionsLoaded),
          ],
        ),
      ],
    );
  }
}

/// Układ bez mapy (brak grafu drogowego): komunikaty i lista utrudnień na ekranie, dok na dole.
class _ListLayout extends ConsumerWidget {
  const _ListLayout({
    required this.route,
    required this.notices,
    required this.decisions,
    required this.decisionsLoaded,
    required this.dockMaxHeight,
  });

  final RouteVM? route;
  final List<Widget> notices;
  final List<Widget> decisions;
  final bool decisionsLoaded;
  final double dockMaxHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final route = this.route;
    final obstructions = ref.watch(obstructionsProvider).value ?? const <ObstructionVM>[];
    final position = ref.watch(myPositionProvider).value;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(SzSpace.s16),
            children: [
              if (route != null) ...[
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: _RouteSummaryPlate(route: route),
                ),
                const SizedBox(height: SzSpace.s8),
              ],
              for (final notice in notices) ...[notice, const SizedBox(height: SzSpace.s8)],
              SectionHeader('Utrudnienia', trailing: Text('${obstructions.length}', style: SzText.number)),
              _ObstructionList(obstructions: sortByDistance(obstructions, position), position: position),
            ],
          ),
        ),
        _AnimatedDock(maxHeight: dockMaxHeight, decisions: decisions, loaded: decisionsLoaded),
      ],
    );
  }
}

/// Dok decyzji wjeżdża od dołu przy nowej decyzji i zjeżdża po odpowiedzi. Bez ruchu, dopóki
/// dane decyzji się wczytują: ekran otwarty z czekającą decyzją od razu pokazuje ją w całości.
class _AnimatedDock extends StatefulWidget {
  const _AnimatedDock({required this.maxHeight, required this.decisions, required this.loaded});

  final double maxHeight;
  final List<Widget> decisions;

  /// Dane decyzji wczytane (zmiana po wczytaniu to nowa decyzja albo odpowiedź).
  final bool loaded;

  @override
  State<_AnimatedDock> createState() => _AnimatedDockState();
}

class _AnimatedDockState extends State<_AnimatedDock> {
  /// Ruch tylko wtedy, gdy dane były wczytane już w poprzedniej klatce.
  bool _animate = false;

  @override
  void didUpdateWidget(_AnimatedDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    _animate = oldWidget.loaded;
  }

  @override
  Widget build(BuildContext context) {
    final decisions = widget.decisions;

    return AnimatedSwitcher(
      duration: _animate ? SzMotion.slow : Duration.zero,
      reverseDuration: _animate ? SzMotion.normal : Duration.zero,
      switchInCurve: SzMotion.enter,
      switchOutCurve: SzMotion.exit,
      transitionBuilder: _dockTransition,
      child: decisions.isEmpty
          ? const SizedBox(key: ValueKey('bez-decyzji'), width: double.infinity)
          : DecisionDock(key: const ValueKey('decyzja'), maxHeight: widget.maxHeight, children: decisions),
    );
  }

  static Widget _dockTransition(Widget child, Animation<double> animation) =>
      _DockTransition(animation: animation, child: child);
}

/// Wysunięcie doku od dołu z przenikaniem. Ustępujący dok nie przyjmuje dotknięć (bez drugiej
/// odpowiedzi na tę samą decyzję).
class _DockTransition extends AnimatedWidget {
  const _DockTransition({required Animation<double> animation, required this.child}) : super(listenable: animation);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final animation = listenable as Animation<double>;

    return IgnorePointer(
      ignoring: animation.status == AnimationStatus.reverse,
      child: SizeTransition(
        sizeFactor: animation,
        axisAlignment: 1, // dół; parametr `alignment` istnieje dopiero w nowszym Flutterze niż 3.35
        child: FadeTransition(opacity: animation, child: child),
      ),
    );
  }
}

/// Dok z decyzjami przypięty do dołu ekranu. Treść przewija się dopiero powyżej [maxHeight];
/// zwykle decyzja mieści się w całości razem z przyciskami.
class DecisionDock extends StatelessWidget {
  const DecisionDock({super.key, required this.children, required this.maxHeight});

  final List<Widget> children;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    return DriverDock(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          primary: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, decision) in children.indexed) ...[
                if (i > 0) const SizedBox(height: SzSpace.s12),
                decision,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Podsumowanie trasy na płytce: czas jako liczba kluczowa, odległość obok, cyfry tabelaryczne.
class _RouteSummaryPlate extends StatelessWidget {
  const _RouteSummaryPlate({required this.route});

  final RouteVM route;

  @override
  Widget build(BuildContext context) {
    final duration = formatDuration(route.seconds);
    final distance = formatDistance(route.meters);
    final secondary = SzText.number.copyWith(color: SzColors.textSecondary);

    return Semantics(
      label: 'Trasa: $duration, $distance',
      excludeSemantics: true,
      child: MapPlate(
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(text: duration, style: SzText.numberLarge),
              TextSpan(text: ' · ', style: secondary),
              TextSpan(text: distance, style: secondary),
            ],
          ),
        ),
      ),
    );
  }
}

/// Płytka „Utrudnienia: N” otwierająca arkusz z listą. Ikona w kolorze krytycznym, gdy któreś
/// utrudnienie blokuje trasy (znaczenie niesie też słowo w arkuszu, nie tylko kolor).
class _ObstructionsPlate extends StatelessWidget {
  const _ObstructionsPlate({required this.count, required this.blocking, required this.onTap});

  final int count;
  final int blocking;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = blocking > 0 ? SzColors.critical : SzColors.textSecondary;

    return Semantics(
      button: true,
      label: 'Utrudnienia: $count. Pokaż listę',
      excludeSemantics: true,
      onTap: onTap,
      child: MapPlate(
        padding: EdgeInsets.zero,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: SzSize.touch),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: SzSpace.s12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.report_outlined, size: SzSize.iconSmall, color: color),
                  const SizedBox(width: SzSpace.s8),
                  Text('Utrudnienia: $count', style: SzText.bodyStrong),
                  const SizedBox(width: SzSpace.s4),
                  const Icon(Icons.keyboard_arrow_up, size: SzSize.iconSmall, color: SzColors.textSecondary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Komunikat stanu na płytce nad mapą: ikona w kolorze stanu i zwykły tekst.
class _MapNotice extends StatelessWidget {
  const _MapNotice({required this.icon, required this.text, this.color = SzColors.textSecondary});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return MapPlate(
      padding: const EdgeInsets.all(SzSpace.s12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: SzSize.icon, color: color),
          const SizedBox(width: SzSpace.s12),
          Expanded(child: Text(text, style: SzText.body)),
        ],
      ),
    );
  }
}

/// Pytanie „Nadal nieprzejezdne?” w promieniu 150 m od utrudnienia, którego kierowca nie oceniał.
class _QuestionDecision extends StatelessWidget {
  const _QuestionDecision({required this.nearby, required this.onAnswer});

  final NearbyObstruction nearby;

  /// `true` = przejezdne, `false` = nadal nieprzejezdne.
  final void Function(bool passable) onAnswer;

  @override
  Widget build(BuildContext context) {
    final o = nearby.obstruction;

    return DecisionBanner(
      icon: obstructionKindIcon(o.kind),
      title: 'Nadal nieprzejezdne?',
      detail:
          '${obstructionKindLabel(o.kind)}, ${formatDistance(nearby.meters)} od Ciebie. '
          'Zgłoszenie: ${o.confirmations} ${plural(o.confirmations, 'osoba', 'osoby', 'osób')}, '
          '${credibilityLabel(o.level)}.',
      why: 'jesteś na miejscu, a Twoja ocena zmienia wiarygodność zgłoszenia.',
      info: o.info,
      positiveLabel: 'Tak, nieprzejezdne',
      negativeLabel: 'Przejezdne',
      onPositive: () => onAnswer(false),
      onNegative: () => onAnswer(true),
    );
  }
}

/// Zawartość arkusza „Utrudnienia”: tytuł z liczbą i lista od najbliższego.
class _ObstructionSheet extends ConsumerWidget {
  const _ObstructionSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final obstructions = ref.watch(obstructionsProvider).value ?? const <ObstructionVM>[];
    final position = ref.watch(myPositionProvider).value;

    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(child: Text('Utrudnienia', style: SzText.title)),
                Text('${obstructions.length}', style: SzText.number),
              ],
            ),
          ),
          if (position != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16),
              child: Text('Od najbliższego', style: SzText.caption),
            ),
          Flexible(
            child: SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.all(SzSpace.s16),
              child: _ObstructionList(obstructions: sortByDistance(obstructions, position), position: position),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lista utrudnień (kafle z wiarygodnością, wiekiem i odległością); pusta: komunikat.
class _ObstructionList extends StatelessWidget {
  const _ObstructionList({required this.obstructions, required this.position});

  final List<ObstructionVM> obstructions;
  final GeoPoint? position;

  @override
  Widget build(BuildContext context) {
    if (obstructions.isEmpty) {
      return const StateNotice(icon: Icons.check_circle_outline, text: 'Brak zgłoszonych utrudnień.');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, o) in obstructions.indexed) ...[
          if (i > 0) const SizedBox(height: SzSpace.s8),
          _ObstructionTile(obstruction: o, position: position),
        ],
      ],
    );
  }
}

/// Kafel utrudnienia: rodzaj, odległość, wiarygodność, wiek i źródło, blokada tras, moja ocena.
class _ObstructionTile extends StatelessWidget {
  const _ObstructionTile({required this.obstruction, required this.position});

  final ObstructionVM obstruction;
  final GeoPoint? position;

  @override
  Widget build(BuildContext context) {
    final o = obstruction;
    final position = this.position;
    final distance = position == null ? null : distanceMeters(position, o.pos).round();
    final myVote = switch (o.myVote) {
      true => 'Twoja ocena: nieprzejezdne',
      false => 'Twoja ocena: przejezdne',
      null => null,
    };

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
              if (distance != null) Text(formatDistance(distance), style: SzText.label),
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
                const Icon(Icons.block_outlined, size: SzSize.iconSmall, color: SzColors.critical),
                const SizedBox(width: SzSpace.s8),
                Expanded(
                  child: Text('Blokuje trasy', style: SzText.labelStrong.copyWith(color: SzColors.critical)),
                ),
              ],
            ),
          ],
          if (myVote != null) ...[const SizedBox(height: SzSpace.s4), Text(myVote, style: SzText.caption)],
        ],
      ),
    );
  }
}

// Powłoka: rola jest NADANA (identityProvider), nie wybierana. Bez nadania: mieszkaniec.
// Góra: pasek łączności, baner odrzuconego komunikatu (na kilka sekund) i nagłówek roli. Pod nim
// jednowierszowy pasek powiadomienia (nowy komunikat, utrudnienie, propozycja, objazd), widoczny na
// każdej zakładce. Dół: nawigacja odpowiednia dla roli.
//
// "Widziane" jest tylko w pamięci: stan z chwili pierwszego odczytu to punkt odniesienia (nie
// zgłasza się jako nowy), z wyjątkiem alarmów sztabu, które pokazują się od razu.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../contracts/models.dart';
import '../features/activation/activation_screen.dart';
import '../features/connectivity/connectivity_screen.dart';
import '../features/connectivity/rejection_labels.dart';
import '../ui/ui.dart';
import 'alert_strip.dart';
import 'providers.dart';
import 'role_destinations.dart';

String _annKey(AnnouncementVM a) => 'a|${a.info.at.millisecondsSinceEpoch}|${a.text}';
String _obsKey(ObstructionVM o) => 'o|${o.edgeId}';
String _propKey(ProposalVM p) => 'p|${p.proposalId}';
String _detourKey(RerouteVM r) => 'd|${r.obstruction.edgeId}|${r.avoids}';

/// Rama ekranów roli: pasek łączności, nagłówek roli, pasek powiadomienia, treść wybranej pozycji
/// i dolna nawigacja.
class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});

  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  int _index = 0;
  Role? _role;

  /// Odrzucenia pokazywane teraz w banerze (etykieta przyczyny → liczba); puste = baner ukryty.
  Map<String, int> _rejections = const {};
  Timer? _rejectionTimer;

  static const Duration _rejectionVisibleFor = Duration(seconds: 4);

  /// Klucze, o których użytkownik już wie (odrzucone, obejrzane lub stan wyjściowy).
  final Set<String> _seen = {};

  /// Klucze, które już się pojawiły (do wykrycia nowego elementu i wibracji).
  final Set<String> _known = {};
  final Set<String> _baselined = {};

  @override
  void dispose() {
    _rejectionTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<SyncStatus>>(syncStatusProvider, _onSyncStatus);
    final identity = ref.watch(identityProvider).value ?? Identity.resident;

    // Zmiana roli (nowe nadanie, unieważnienie) zaczyna od ekranu startowego roli.
    if (_role != identity.role) {
      _role = identity.role;
      _index = 0;
    }

    final destinations = destinationsFor(identity.role);
    final index = _index.clamp(0, destinations.length - 1);
    final onTab = destinations[index].label;
    final isDriver = identity.role == Role.driver;

    final announcements = ref.watch(announcementsProvider).value;
    final obstructions = ref.watch(obstructionsProvider).value;
    final proposals = isDriver ? ref.watch(proposalsProvider).value : null;
    final detour = isDriver ? ref.watch(rerouteProposalProvider).value : null;

    _baselineAll(
      announcements: announcements,
      obstructions: obstructions,
      proposals: proposals,
      detour: detour,
      detourKnown: isDriver && ref.watch(rerouteProposalProvider).hasValue,
    );
    _listenForArrivals(isDriver: isDriver);

    // Zakładka otwarta = jej treść jest widziana.
    if (onTab == kTabAnnouncements && announcements != null) _seen.addAll(announcements.map(_annKey));
    if (onTab == kTabQueue && proposals != null) _seen.addAll(proposals.map(_propKey));
    if (onTab == kTabMap && obstructions != null) _seen.addAll(obstructions.map(_obsKey));

    final unseenAnn = (announcements ?? const <AnnouncementVM>[]).where((a) => !_seen.contains(_annKey(a))).toList()
      ..sort(_alarmsFirstThenNewest);
    final unseenProposals = (proposals ?? const <ProposalVM>[]).where((p) => !_seen.contains(_propKey(p))).toList();
    final unseenObs = (obstructions ?? const <ObstructionVM>[]).where((o) => !_seen.contains(_obsKey(o))).toList();

    final strip = _buildStrip(
      destinations: destinations,
      onTab: onTab,
      unseenAnn: unseenAnn,
      unseenProposals: unseenProposals,
      unseenObs: unseenObs,
      detour: detour,
    );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConnectivityBar(onTap: _openConnectivity),
            AnimatedSwitcher(
              duration: SzMotion.normal,
              switchInCurve: SzMotion.enter,
              switchOutCurve: SzMotion.exit,
              transitionBuilder: _revealTransition,
              child: _buildRejectionNotice(),
            ),
            RoleHeader(
              identity: identity,
              trailing: IconButton(
                tooltip: 'Aktywacja urządzenia',
                iconSize: SzSize.iconSmall,
                color: SzColors.textSecondary,
                constraints: const BoxConstraints(minWidth: SzSize.touch, minHeight: SzSize.touch),
                icon: const Icon(Icons.vpn_key_outlined),
                onPressed: _openActivation,
              ),
            ),
            AnimatedSwitcher(
              duration: SzMotion.normal,
              switchInCurve: SzMotion.enter,
              switchOutCurve: SzMotion.exit,
              transitionBuilder: _revealTransition,
              child: strip ?? const SizedBox.shrink(),
            ),
            Expanded(
              child: KeyedSubtree(
                key: ValueKey('${identity.role.name}/$index'),
                child: destinations[index].builder(context),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SzBottomNav(
        items: destinations
            .map(
              (d) => SzNavItem(
                label: d.label,
                icon: d.icon,
                badge: switch (d.label) {
                  kTabAnnouncements => unseenAnn.length,
                  kTabQueue when isDriver => proposals?.length ?? 0,
                  _ => 0,
                },
              ),
            )
            .toList(),
        selectedIndex: index,
        onSelected: _select,
      ),
    );
  }

  /// Pasek powiadomienia: najpierw alarm sztabu, potem objazd, propozycja, utrudnienie i zwykły
  /// komunikat. Nie pokazuje się na zakładce, która już tę treść wyświetla.
  Widget? _buildStrip({
    required List<RoleDestination> destinations,
    required String onTab,
    required List<AnnouncementVM> unseenAnn,
    required List<ProposalVM> unseenProposals,
    required List<ObstructionVM> unseenObs,
    required RerouteVM? detour,
  }) {
    final mapTab = _tab(destinations, kTabMap);
    final annTab = _tab(destinations, kTabAnnouncements);
    final queueTab = _tab(destinations, kTabQueue);
    final alarmFirst = unseenAnn.isNotEmpty && unseenAnn.first.alarm;
    final detourUnseen = detour != null && !_seen.contains(_detourKey(detour));

    if (alarmFirst && onTab != kTabAnnouncements) return _announcementStrip(unseenAnn, annTab);
    if (detour != null && detourUnseen && onTab != kTabMap) {
      return AlertStrip(
        key: ValueKey(_detourKey(detour)),
        icon: Icons.alt_route_outlined,
        text: 'Objazd czeka na decyzję',
        actionLabel: 'Pokaż',
        onAction: () => _select(mapTab),
        onDismiss: () => _dismiss([_detourKey(detour)]),
      );
    }
    if (unseenProposals.isNotEmpty && onTab != kTabQueue) {
      return AlertStrip(
        key: ValueKey(_propKey(unseenProposals.first)),
        icon: Icons.assignment_outlined,
        text: 'Nowa propozycja zlecenia',
        badge: _moreBadge(unseenProposals.length),
        actionLabel: 'Pokaż',
        onAction: () => _select(queueTab),
        onDismiss: () => _dismiss(unseenProposals.map(_propKey)),
      );
    }
    if (unseenObs.isNotEmpty && onTab != kTabMap) {
      final o = unseenObs.first;
      final hasMap = mapTab >= 0;

      return AlertStrip(
        key: ValueKey(_obsKey(o)),
        icon: obstructionKindIcon(o.kind),
        text: 'Utrudnienie: ${obstructionKindLabel(o.kind)} · ${credibilityLabel(o.level)}',
        badge: _moreBadge(unseenObs.length),
        actionLabel: hasMap ? 'Pokaż' : 'Dobrze',
        onAction: () => hasMap ? _select(mapTab) : _dismiss(unseenObs.map(_obsKey)),
        onDismiss: () => _dismiss(unseenObs.map(_obsKey)),
      );
    }
    if (unseenAnn.isNotEmpty && onTab != kTabAnnouncements) return _announcementStrip(unseenAnn, annTab);

    return null;
  }

  Widget _announcementStrip(List<AnnouncementVM> unseen, int annTab) {
    final a = unseen.first;

    return AlertStrip(
      key: ValueKey(_annKey(a)),
      critical: a.alarm,
      icon: a.alarm ? Icons.report_outlined : Icons.campaign_outlined,
      text: a.text,
      badge: _moreBadge(unseen.length),
      actionLabel: 'Pokaż',
      onAction: () => _select(annTab),
      onDismiss: () => _dismiss(unseen.map(_annKey)),
    );
  }

  static String? _moreBadge(int count) => count > 1 ? '+${count - 1}' : null;

  static int _alarmsFirstThenNewest(AnnouncementVM a, AnnouncementVM b) {
    if (a.alarm != b.alarm) return a.alarm ? -1 : 1;

    return b.info.at.compareTo(a.info.at);
  }

  static int _tab(List<RoleDestination> destinations, String label) => destinations.indexWhere((d) => d.label == label);

  /// Stan wyjściowy każdego źródła przy pierwszym odczycie (alarmy i objazd i tak są nowe).
  void _baselineAll({
    required List<AnnouncementVM>? announcements,
    required List<ObstructionVM>? obstructions,
    required List<ProposalVM>? proposals,
    required RerouteVM? detour,
    required bool detourKnown,
  }) {
    if (announcements != null) {
      _baseline('a', announcements.map(_annKey), alwaysNew: announcements.where((a) => a.alarm).map(_annKey));
    }
    if (obstructions != null) _baseline('o', obstructions.map(_obsKey));
    if (proposals != null) _baseline('p', proposals.map(_propKey));
    if (detourKnown) {
      final keys = [if (detour != null) _detourKey(detour)];
      _baseline('d', keys, alwaysNew: keys);
    }
  }

  /// Zapisuje stan wyjściowy danego źródła przy pierwszym odczycie.
  void _baseline(String source, Iterable<String> keys, {Iterable<String> alwaysNew = const []}) {
    if (!_baselined.add(source)) return;
    final fresh = alwaysNew.toSet();
    _known.addAll(keys);
    _seen.addAll(keys.where((k) => !fresh.contains(k)));
  }

  /// Wibracja tylko przy NOWYM alarmie, propozycji lub objeździe.
  void _listenForArrivals({required bool isDriver}) {
    ref.listen(announcementsProvider, (_, next) {
      final list = next.value ?? const <AnnouncementVM>[];
      final fresh = _arrived('a', list.map(_annKey));
      if (list.any((a) => a.alarm && fresh.contains(_annKey(a)))) _buzz();
    });
    ref.listen(obstructionsProvider, (_, next) => _arrived('o', (next.value ?? const <ObstructionVM>[]).map(_obsKey)));
    if (!isDriver) return;

    ref.listen(proposalsProvider, (_, next) {
      if (_arrived('p', (next.value ?? const <ProposalVM>[]).map(_propKey)).isNotEmpty) _buzz();
    });
    ref.listen(rerouteProposalProvider, (_, next) {
      final r = next.value;
      if (r != null && _arrived('d', [_detourKey(r)]).isNotEmpty) _buzz();
    });
  }

  /// Nowe klucze względem znanych; dla pierwszych danych nic (robi to [_baseline]).
  List<String> _arrived(String source, Iterable<String> keys) {
    if (!_baselined.contains(source)) return const [];
    final fresh = keys.where((k) => !_known.contains(k)).toList();
    _known.addAll(fresh);

    return fresh;
  }

  void _buzz() => HapticFeedback.heavyImpact();

  void _dismiss(Iterable<String> keys) => setState(() => _seen.addAll(keys));

  Widget _buildRejectionNotice() {
    if (_rejections.isEmpty) return const SizedBox.shrink();

    final reasons = _rejections.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    return RejectionNotice(
      key: const ValueKey('rejection-notice'),
      count: rejectedTotal(_rejections),
      reason: reasons.map((e) => e.key).join(', '),
    );
  }

  /// Wzrost liczby odrzuceń pokazuje baner na [_rejectionVisibleFor]. Kolejne odrzucenia
  /// w tym czasie dopisują się do banera i przedłużają go. Pierwsza wartość statusu to stan
  /// wyjściowy, nie nowe odrzucenie.
  void _onSyncStatus(AsyncValue<SyncStatus>? previous, AsyncValue<SyncStatus> next) {
    final before = previous?.value?.rejected;
    final after = next.value?.rejected;
    if (before == null || after == null) return;

    final grown = <String, int>{};
    for (final MapEntry(:key, :value) in after.entries) {
      final delta = value - (before[key] ?? 0);
      if (delta > 0) grown.update(rejectionLabel(key), (n) => n + delta, ifAbsent: () => delta);
    }
    if (grown.isEmpty) return;

    _rejectionTimer?.cancel();
    _rejectionTimer = Timer(_rejectionVisibleFor, _hideRejections);
    final merged = {..._rejections};
    grown.forEach((reason, n) => merged.update(reason, (m) => m + n, ifAbsent: () => n));
    setState(() => _rejections = merged);
  }

  void _hideRejections() {
    if (mounted) setState(() => _rejections = const {});
  }

  void _select(int index) {
    if (index < 0) return;
    setState(() => _index = index);
  }

  void _openConnectivity() =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ConnectivityScreen()));

  void _openActivation() =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ActivationScreen()));

  static Widget _revealTransition(Widget child, Animation<double> animation) => SizeTransition(
    sizeFactor: animation,
    axisAlignment: -1, // góra; parametr `alignment` istnieje dopiero w nowszym Flutterze niż 3.35
    child: FadeTransition(opacity: animation, child: child),
  );
}

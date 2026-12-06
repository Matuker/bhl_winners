// Powłoka: rola jest NADANA (identityProvider), nie wybierana. Bez nadania: mieszkaniec.
// Góra: pasek łączności i nagłówek roli. Pod nim jednowierszowy pasek powiadomienia (nowy komunikat,
// utrudnienie, propozycja, objazd), widoczny na każdej zakładce. Dół: nawigacja odpowiednia dla roli.
//
// "Widziane" jest tylko w pamięci: stan z chwili pierwszego odczytu to punkt odniesienia (nie
// zgłasza się jako nowy), z wyjątkiem alarmów sztabu, które pokazują się od razu.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../contracts/models.dart';
import '../features/activation/activation_screen.dart';
import '../features/connectivity/connectivity_screen.dart';
import '../ui/ui.dart';
import 'alert_strip.dart';
import 'providers.dart';
import 'role_destinations.dart';

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});

  @override
  ConsumerState<Shell> createState() => _ShellState();
}

String _annKey(AnnouncementVM a) => 'a|${a.info.at.millisecondsSinceEpoch}|${a.text}';
String _obsKey(ObstructionVM o) => 'o|${o.edgeId}';
String _propKey(ProposalVM p) => 'p|${p.proposalId}';
String _detourKey(RerouteVM r) => 'd|${r.obstruction.edgeId}|${r.avoids}';

class _ShellState extends ConsumerState<Shell> {
  int _index = 0;
  Role? _role;

  /// Klucze, o których użytkownik już wie (odrzucone, obejrzane lub stan wyjściowy).
  final Set<String> _seen = {};

  /// Klucze, które już się pojawiły (do wykrycia nowego elementu i wibracji).
  final Set<String> _known = {};
  final Set<String> _baselined = {};

  /// Zapisuje stan wyjściowy danego źródła przy pierwszym odczycie.
  void _baseline(String source, Iterable<String> keys, {Iterable<String> alwaysNew = const []}) {
    if (!_baselined.add(source)) return;
    final fresh = alwaysNew.toSet();
    for (final k in keys) {
      _known.add(k);
      if (!fresh.contains(k)) _seen.add(k);
    }
  }

  /// Nowe klucze względem znanych; dla pierwszych danych nic (robi to [_baseline]).
  List<String> _arrived(String source, Iterable<String> keys) {
    if (!_baselined.contains(source)) return const [];
    final fresh = [for (final k in keys) if (!_known.contains(k)) k];
    _known.addAll(fresh);
    return fresh;
  }

  void _buzz() => HapticFeedback.heavyImpact();

  int _tab(List<RoleDestination> d, String label) => d.indexWhere((x) => x.label == label);

  @override
  Widget build(BuildContext context) {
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

    if (announcements != null) {
      _baseline('a', announcements.map(_annKey),
          alwaysNew: announcements.where((a) => a.alarm).map(_annKey));
    }
    if (obstructions != null) _baseline('o', obstructions.map(_obsKey));
    if (proposals != null) _baseline('p', proposals.map(_propKey));
    if (isDriver && ref.watch(rerouteProposalProvider).hasValue) {
      _baseline('d', detour == null ? const [] : [_detourKey(detour)], alwaysNew: detour == null ? const [] : [_detourKey(detour)]);
    }

    // Wibracja tylko przy NOWYM alarmie, propozycji lub objeździe.
    ref.listen(announcementsProvider, (_, next) {
      final list = next.value ?? const <AnnouncementVM>[];
      final fresh = _arrived('a', list.map(_annKey));
      if (list.any((a) => a.alarm && fresh.contains(_annKey(a)))) _buzz();
    });
    ref.listen(obstructionsProvider, (_, next) => _arrived('o', (next.value ?? const <ObstructionVM>[]).map(_obsKey)));
    if (isDriver) {
      ref.listen(proposalsProvider, (_, next) {
        if (_arrived('p', (next.value ?? const <ProposalVM>[]).map(_propKey)).isNotEmpty) _buzz();
      });
      ref.listen(rerouteProposalProvider, (_, next) {
        final r = next.value;
        if (r != null && _arrived('d', [_detourKey(r)]).isNotEmpty) _buzz();
      });
    }

    // Zakładka otwarta = jej treść jest widziana.
    if (onTab == kTabAnnouncements && announcements != null) {
      _seen.addAll(announcements.map(_annKey));
    }
    if (onTab == kTabQueue && proposals != null) _seen.addAll(proposals.map(_propKey));
    if (onTab == kTabMap && obstructions != null) _seen.addAll(obstructions.map(_obsKey));

    final unseenAnn = [
      for (final a in announcements ?? const <AnnouncementVM>[])
        if (!_seen.contains(_annKey(a))) a
    ]..sort((a, b) {
        if (a.alarm != b.alarm) return a.alarm ? -1 : 1;
        return b.info.at.compareTo(a.info.at);
      });
    final unseenProposals = [
      for (final p in proposals ?? const <ProposalVM>[])
        if (!_seen.contains(_propKey(p))) p
    ];
    final unseenObs = [
      for (final o in obstructions ?? const <ObstructionVM>[])
        if (!_seen.contains(_obsKey(o))) o
    ];

    final mapTab = _tab(destinations, kTabMap);
    final annTab = _tab(destinations, kTabAnnouncements);
    final queueTab = _tab(destinations, kTabQueue);

    void go(int i) => setState(() => _index = i);
    void dismiss(Iterable<String> keys) => setState(() => _seen.addAll(keys));

    Widget? strip;
    final alarmFirst = unseenAnn.isNotEmpty && unseenAnn.first.alarm;
    if (alarmFirst && onTab != kTabAnnouncements) {
      strip = _announcementStrip(unseenAnn, annTab, go, dismiss);
    } else if (detour != null && onTab != kTabMap && !_seen.contains(_detourKey(detour))) {
      strip = AlertStrip(
        key: ValueKey(_detourKey(detour)),
        icon: Icons.alt_route_outlined,
        text: 'Objazd czeka na decyzję',
        actionLabel: 'Pokaż',
        onAction: () => go(mapTab),
        onDismiss: () => dismiss([_detourKey(detour)]),
      );
    } else if (unseenProposals.isNotEmpty && onTab != kTabQueue) {
      strip = AlertStrip(
        key: ValueKey(_propKey(unseenProposals.first)),
        icon: Icons.assignment_outlined,
        text: 'Nowa propozycja zlecenia',
        badge: unseenProposals.length > 1 ? '+${unseenProposals.length - 1}' : null,
        actionLabel: 'Pokaż',
        onAction: () => go(queueTab),
        onDismiss: () => dismiss(unseenProposals.map(_propKey)),
      );
    } else if (unseenObs.isNotEmpty && onTab != kTabMap) {
      final o = unseenObs.first;
      strip = AlertStrip(
        key: ValueKey(_obsKey(o)),
        icon: obstructionKindIcon(o.kind),
        text: 'Utrudnienie: ${obstructionKindLabel(o.kind)} · ${credibilityLabel(o.level)}',
        badge: unseenObs.length > 1 ? '+${unseenObs.length - 1}' : null,
        actionLabel: mapTab >= 0 ? 'Pokaż' : 'Dobrze',
        onAction: () {
          if (mapTab >= 0) {
            go(mapTab);
          } else {
            dismiss(unseenObs.map(_obsKey));
          }
        },
        onDismiss: () => dismiss(unseenObs.map(_obsKey)),
      );
    } else if (unseenAnn.isNotEmpty && onTab != kTabAnnouncements) {
      strip = _announcementStrip(unseenAnn, annTab, go, dismiss);
    }

    int? badgeFor(String label) => switch (label) {
          kTabAnnouncements => unseenAnn.length,
          kTabQueue => isDriver ? (proposals?.length ?? 0) : 0,
          _ => 0,
        };

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            ConnectivityBar(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const ConnectivityScreen()),
              ),
            ),
            RoleHeader(
              identity: identity,
              trailing: IconButton(
                tooltip: 'Aktywacja urządzenia',
                iconSize: SzSize.icon,
                constraints: const BoxConstraints(minWidth: SzSize.touch, minHeight: SzSize.touch),
                icon: const Icon(Icons.vpn_key_outlined),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const ActivationScreen()),
                ),
              ),
            ),
            ?strip,
            Expanded(
              child: KeyedSubtree(
                key: ValueKey('${identity.role.name}/$index'),
                child: destinations[index].builder(context),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: SzColors.border, width: SzSize.border)),
        ),
        child: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: go,
          destinations: [
            for (final d in destinations)
              NavigationDestination(
                icon: _badged(Icon(d.icon), badgeFor(d.label) ?? 0),
                label: d.label,
              ),
          ],
        ),
      ),
    );
  }

  Widget _badged(Widget icon, int count) =>
      count <= 0 ? icon : Badge(label: Text('$count'), child: icon);

  Widget _announcementStrip(
    List<AnnouncementVM> unseen,
    int annTab,
    void Function(int) go,
    void Function(Iterable<String>) dismiss,
  ) {
    final a = unseen.first;
    return AlertStrip(
      key: ValueKey(_annKey(a)),
      critical: a.alarm,
      icon: a.alarm ? Icons.report_outlined : Icons.campaign_outlined,
      text: a.text,
      badge: unseen.length > 1 ? '+${unseen.length - 1}' : null,
      actionLabel: 'Pokaż',
      onAction: () => go(annTab),
      onDismiss: () => dismiss(unseen.map(_annKey)),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../driver/driver_widgets.dart' show distanceMeters;
import '../../map/map_markers.dart' show MapLabelSize;
import '../../map/sztafeta_map.dart' show SztafetaMap;
import '../../ui/ui.dart';
import 'resident_sites.dart';
import 'site_detail_screen.dart';

/// Komunikat w miejscu treści: brak punktów, puste filtry, brak mapy offline.
typedef _NoticeData = ({IconData icon, String title, String text});

/// Mapa pomocy: ekran startowy mieszkańca (krok 9 pokazu). Tylko odczyt.
/// Treść bez Scaffold: powłoka dodaje pasek łączności, nagłówek roli i dolną nawigację.
/// Mapa zajmuje całą powierzchnię pod nagłówkiem roli; przełącznik Mapa/Lista i filtry rodzaju
/// leżą na nieprzezroczystych płytkach nad nią (w widoku listy te same płytki leżą nad listą).
class ResidentHome extends ConsumerStatefulWidget {
  const ResidentHome({super.key});

  @override
  ConsumerState<ResidentHome> createState() => _ResidentHomeState();
}

class _ResidentHomeState extends ConsumerState<ResidentHome> {
  /// Odstęp płytek sterowania od górnej krawędzi mapy.
  static const double _controlsTop = SzSpace.s12;

  static const _NoticeData _noSites = (
    icon: Icons.location_off_outlined,
    title: 'Brak punktów pomocy',
    text: 'Punkty pojawią się, gdy telefon odbierze dane od sztabu albo od urządzeń w pobliżu.',
  );

  static const _NoticeData _noneInFilter = (
    icon: Icons.filter_alt_off_outlined,
    title: 'Brak punktów w wybranych kategoriach',
    text: 'Wyłącz część filtrów, żeby zobaczyć więcej punktów.',
  );

  static const _NoticeData _noMap = (
    icon: Icons.map_outlined,
    title: 'Mapa offline niedostępna',
    text: 'W aplikacji brakuje grafu drogowego. Lista punktów działa w widoku „Lista”.',
  );

  final Set<SiteKind> _filter = {};
  bool _showMap = true;

  final GlobalKey _controlsKey = GlobalKey();

  /// Zmierzona wysokość płytek sterowania nad mapą (zależy od skali tekstu i szerokości ekranu);
  /// `null` przed pierwszym pomiarem.
  double? _controlsExtent;

  /// Kadr startowy mapy: punkty pod płytkami sterowania, z miejscem na etykiety wieku skrajnych
  /// znaczników (pod lub nad znacznikiem, do połowy szerokości w bok; rosną ze skalą tekstu).
  static EdgeInsets _mapFitPadding(double controlsExtent, TextScaler textScaler) {
    final labelRoom = SzSize.marker / 2 + MapLabelSize.gap + textScaler.scale(MapLabelSize.height(1));
    final side = textScaler.scale(MapLabelSize.estimatedWidth) / 2;

    return EdgeInsets.fromLTRB(side, _controlsTop + controlsExtent + labelRoom, side, labelRoom);
  }

  /// Po klatce: wysokość płytek do kadru startowego mapy. Przebudowa tylko przy zmianie.
  void _measureControls(Duration _) {
    final box = _controlsKey.currentContext?.findRenderObject();
    if (!mounted || box is! RenderBox || !box.hasSize) return;

    final extent = box.size.height;
    if (extent != _controlsExtent) setState(() => _controlsExtent = extent);
  }

  void _openSite(SiteVM site) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SiteDetailScreen(siteId: site.id)));

  void _changeView(bool showMap) => setState(() => _showMap = showMap);

  void _toggleFilter(SiteKind kind) => setState(() {
    if (!_filter.remove(kind)) _filter.add(kind);
  });

  /// Komunikat zamiast punktów; w trakcie wczytywania żaden (mapa rysuje się bez znaczników).
  _NoticeData? _noticeFor(bool loaded, List<SiteVM> all, List<ResidentSite> visible) {
    if (!loaded) return null;
    if (all.every((site) => site.kind == SiteKind.warehouse)) return _noSites;

    return visible.isEmpty ? _noneInFilter : null;
  }

  @override
  Widget build(BuildContext context) {
    final sitesAsync = ref.watch(sitesProvider);
    final me = ref.watch(myPositionProvider).value;
    final graph = ref.watch(roadGraphProvider);
    final obstructions = ref.watch(obstructionsProvider).value ?? const <ObstructionVM>[];

    final loaded = sitesAsync.hasValue;
    final all = sitesAsync.value ?? const <SiteVM>[];
    final visible = visibleSites(all, me, _filter);
    final notice = _noticeFor(loaded, all, visible);

    final controls = _Controls(
      showMap: _showMap,
      onViewChanged: _changeView,
      filter: _filter,
      onFilterToggled: _toggleFilter,
      count: loaded ? visible.length : null,
    );

    if (_showMap && graph != null) {
      WidgetsBinding.instance.addPostFrameCallback(_measureControls);
      final controlsExtent = _controlsExtent;

      return Stack(
        children: [
          // Mapa powstaje po pomiarze płytek (jedna klatka), żeby kadr startowy zaczynał się pod nimi.
          if (controlsExtent != null)
            Positioned.fill(
              child: SztafetaMap(
                // Po wczytaniu punktów mapa powstaje od nowa, żeby kadr startowy objął wszystkie.
                key: ValueKey(loaded),
                graph: graph,
                sites: visible.map((item) => item.site).toList(),
                obstructions: obstructions,
                myPosition: me,
                onSiteTap: _openSite,
                fitPadding: _mapFitPadding(controlsExtent, MediaQuery.textScalerOf(context)),
              ),
            ),
          Positioned(
            top: _controlsTop,
            left: 0,
            right: 0,
            child: KeyedSubtree(key: _controlsKey, child: controls),
          ),
          if (notice != null)
            Positioned(
              left: SzSpace.s16,
              right: SzSpace.s16,
              bottom: SzSpace.s16,
              child: MapPlate(
                padding: const EdgeInsets.all(SzSpace.s16),
                child: _Notice(notice: notice),
              ),
            ),
        ],
      );
    }

    final effectiveNotice = _showMap ? _noMap : notice;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: _controlsTop),
        controls,
        Expanded(
          child: switch ((effectiveNotice, loaded)) {
            (final _NoticeData shown, _) => _ListNotice(notice: shown),
            // W trakcie wczytywania mówi o tym pasek nad listą („Wczytywanie punktów”).
            (null, false) => const SizedBox.shrink(),
            (null, true) => _SiteList(
              sites: visible,
              onOpen: _openSite,
              byDistance: sortedByDistance(visible),
              obstructions: _byDistanceTo(obstructions, me),
              position: me,
            ),
          },
        ),
      ],
    );
  }
}

/// Sterowanie widokiem: pasek z tytułem, liczbą punktów i przełącznikiem Mapa/Lista,
/// pod nim filtry rodzaju przewijane poziomo. Te same płytki leżą nad mapą i nad listą.
class _Controls extends StatelessWidget {
  const _Controls({
    required this.showMap,
    required this.onViewChanged,
    required this.filter,
    required this.onFilterToggled,
    required this.count,
  });

  final bool showMap;
  final ValueChanged<bool> onViewChanged;
  final Set<SiteKind> filter;
  final ValueChanged<SiteKind> onFilterToggled;

  /// Liczba widocznych punktów; `null` w trakcie wczytywania.
  final int? count;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16),
          child: _Toolbar(showMap: showMap, onViewChanged: onViewChanged, count: count),
        ),
        const SizedBox(height: SzSpace.s8),
        // Przewijane do krawędzi ekranu; ostatni filtr da się w całości przesunąć w kadr.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16),
          child: Row(
            spacing: SzSpace.s8,
            children: residentKinds
                .map(
                  (kind) => _FilterChip(
                    label: residentFilterLabel(kind),
                    icon: siteKindIcon(kind),
                    selected: filter.contains(kind),
                    onTap: () => onFilterToggled(kind),
                  ),
                )
                .toList(),
          ),
        ),
      ],
    );
  }
}

/// Płytka z tytułem ekranu, liczbą widocznych punktów i przełącznikiem widoku po prawej.
class _Toolbar extends StatelessWidget {
  const _Toolbar({required this.showMap, required this.onViewChanged, required this.count});

  final bool showMap;
  final ValueChanged<bool> onViewChanged;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final count = this.count;

    return MapPlate(
      padding: EdgeInsets.zero,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: SzSpace.s12, vertical: SzSpace.s8),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(header: true, child: const Text('Mapa pomocy', style: SzText.bodyStrong)),
                    // Zawsze jedna linia: wysokość płytki nie zmienia się po wczytaniu ani po filtrze,
                    // więc kadr startowy mapy liczony pod płytkami zostaje aktualny.
                    Text(
                      count == null ? 'Wczytywanie punktów' : '$count ${plural(count, 'punkt', 'punkty', 'punktów')}',
                      style: SzText.caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
            const VerticalDivider(width: SzSize.border, thickness: SzSize.border, color: SzColors.border),
            _ViewSegment(label: 'Mapa', icon: Icons.map_outlined, selected: showMap, onTap: () => onViewChanged(true)),
            const VerticalDivider(width: SzSize.border, thickness: SzSize.border, color: SzColors.border),
            _ViewSegment(
              label: 'Lista',
              icon: Icons.list_outlined,
              selected: !showMap,
              onTap: () => onViewChanged(false),
            ),
          ],
        ),
      ),
    );
  }
}

/// Jedna pozycja przełącznika widoku: zaznaczona ma tło [SzColors.accentSubtle] i ikonę w akcencie.
class _ViewSegment extends StatelessWidget {
  const _ViewSegment({required this.label, required this.icon, required this.selected, required this.onTap});

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? SzColors.accentSubtle : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: SzSize.touch, minWidth: SzSize.touch),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: SzSpace.s12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: SzSize.iconSmall, color: selected ? SzColors.accent : SzColors.textSecondary),
                  const SizedBox(width: SzSpace.s8),
                  Text(
                    label,
                    style: SzText.bodyStrong.copyWith(color: selected ? SzColors.text : SzColors.textSecondary),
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

/// Filtr rodzaju punktu na płytce. Zaznaczony: tło [SzColors.accentSubtle], ramka akcentu 2 dp
/// i znacznik „check” zamiast ikony rodzaju (stan niesie kształt, nie tylko kolor).
class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.icon, required this.selected, required this.onTap});

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: 'Filtr: $label',
      excludeSemantics: true,
      child: Material(
        color: selected ? SzColors.accentSubtle : SzColors.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: SzRadius.normalAll,
          side: selected
              ? const BorderSide(color: SzColors.accent, width: SzSize.borderSelected)
              : const BorderSide(color: SzColors.border, width: SzSize.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: SzSize.touch),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: SzSpace.s12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    selected ? Icons.check : icon,
                    size: SzSize.iconSmall,
                    color: selected ? SzColors.accent : SzColors.textSecondary,
                  ),
                  const SizedBox(width: SzSpace.s8),
                  Text(label, style: SzText.bodyStrong),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Widok listy: „najbliżej mnie”, karty punktów bez ramek.
/// Pod punktami: bieżące utrudnienia na drogach (tylko odczyt — mieszkaniec nie ma klucza, więc ich nie ocenia).
class _SiteList extends StatelessWidget {
  const _SiteList({
    required this.sites,
    required this.onOpen,
    required this.byDistance,
    this.obstructions = const [],
    this.position,
  });

  final List<ResidentSite> sites;
  final ValueChanged<SiteVM> onOpen;
  final bool byDistance;
  final List<ObstructionVM> obstructions;
  final GeoPoint? position;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(SzSpace.s16),
      children: [
        _SortNote(byDistance: byDistance),
        for (final item in sites) ...[
          const SizedBox(height: SzSpace.s8),
          _SiteCard(item: item, onTap: () => onOpen(item.site)),
        ],
        if (obstructions.isNotEmpty) ...[
          SectionHeader('Utrudnienia na drogach', trailing: Text('${obstructions.length}', style: SzText.number)),
          for (final o in obstructions) ...[
            _ObstructionRow(obstruction: o, position: position),
            const SizedBox(height: SzSpace.s8),
          ],
        ],
      ],
    );
  }
}

/// Utrudnienie na liście mieszkańca: rodzaj, odległość, wiarygodność i wiek informacji.
class _ObstructionRow extends StatelessWidget {
  const _ObstructionRow({required this.obstruction, required this.position});

  final ObstructionVM obstruction;
  final GeoPoint? position;

  @override
  Widget build(BuildContext context) {
    final o = obstruction;
    final me = position;

    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(obstructionKindIcon(o.kind), size: SzSize.icon, color: SzColors.critical),
              const SizedBox(width: SzSpace.s12),
              Expanded(child: Text(obstructionKindLabel(o.kind), style: SzText.bodyStrong)),
              if (me != null) Text(formatDistance(distanceMeters(me, o.pos)), style: SzText.label),
            ],
          ),
          const SizedBox(height: SzSpace.s8),
          CredibilityBar(level: o.level, confirmations: o.confirmations),
          const SizedBox(height: SzSpace.s8),
          AgeTag.fromInfo(o.info),
        ],
      ),
    );
  }
}

/// Utrudnienia od najbliższego (bez pozycji telefonu: w kolejności z danych).
List<ObstructionVM> _byDistanceTo(List<ObstructionVM> all, GeoPoint? me) {
  final sorted = [...all];
  if (me != null) {
    sorted.sort((a, b) => distanceMeters(me, a.pos).compareTo(distanceMeters(me, b.pos)));
  }

  return sorted;
}

/// Jak ułożona jest lista: od najbliższego punktu albo alfabetycznie (brak pozycji telefonu).
class _SortNote extends StatelessWidget {
  const _SortNote({required this.byDistance});

  final bool byDistance;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          byDistance ? Icons.near_me_outlined : Icons.sort_by_alpha_outlined,
          size: SzSize.iconSmall,
          color: SzColors.textSecondary,
        ),
        const SizedBox(width: SzSpace.s8),
        Expanded(
          child: Text(
            byDistance
                ? 'Najbliżej mnie: od najbliższego punktu.'
                : 'Brak pozycji telefonu: punkty ułożone alfabetycznie.',
            style: SzText.caption,
          ),
        ),
      ],
    );
  }
}

/// Karta punktu na liście: rodzaj na kafelku, nazwa, odległość, stan (ikona + słowo) i wiek informacji.
/// Bez ramki: poziom niesie odcień powierzchni.
class _SiteCard extends StatelessWidget {
  const _SiteCard({required this.item, required this.onTap});

  final ResidentSite item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final site = item.site;
    final info = site.info;
    final subtitle = switch (item.distanceM) {
      final double distance => '${siteKindLabel(site.kind)} · ${formatDistance(distance)}',
      null => siteKindLabel(site.kind),
    };

    return Material(
      color: SzColors.surface,
      shape: RoundedRectangleBorder(borderRadius: SzRadius.normalAll),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: SzSize.touch),
          child: Padding(
            padding: const EdgeInsets.all(SzSpace.s16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconTile(icon: siteKindIcon(site.kind), color: SzColors.textSecondary),
                const SizedBox(width: SzSpace.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(site.name, style: SzText.bodyStrong),
                      Text(subtitle, style: SzText.caption),
                      const SizedBox(height: SzSpace.s12),
                      Wrap(
                        spacing: SzSpace.s16,
                        runSpacing: SzSpace.s4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          // Bez stanu i bez wieku: jedno zdanie zamiast „Brak danych” i „Brak informacji”.
                          if (site.avail != null || info != null) AvailabilityChip(availability: site.avail),
                          if (info != null) AgeTag.fromInfo(info) else const _NoStateInfo(),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: SzSpace.s8),
                const Icon(Icons.chevron_right, size: SzSize.icon, color: SzColors.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Punkt, o którym nikt jeszcze nie podał stanu: ikona pytajnika i słowo, bez koloru stanu.
class _NoStateInfo extends StatelessWidget {
  const _NoStateInfo();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(availabilityIcon(null), size: SzSize.iconSmall, color: SzColors.textSecondary),
        const SizedBox(width: SzSpace.s4),
        Flexible(
          child: Text('Brak informacji o stanie', style: SzText.labelStrong.copyWith(color: SzColors.textSecondary)),
        ),
      ],
    );
  }
}

/// Komunikat w widoku listy (albo zamiast mapy): na karcie u góry obszaru treści.
class _ListNotice extends StatelessWidget {
  const _ListNotice({required this.notice});

  final _NoticeData notice;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(SzSpace.s16),
      child: Align(
        alignment: Alignment.topCenter,
        child: Surface(child: _Notice(notice: notice)),
      ),
    );
  }
}

/// Treść komunikatu: ikona, tytuł i wyjaśnienie, co zrobić.
class _Notice extends StatelessWidget {
  const _Notice({required this.notice});

  final _NoticeData notice;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(notice.icon, size: SzSize.icon, color: SzColors.textSecondary),
        const SizedBox(width: SzSpace.s12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(notice.title, style: SzText.bodyStrong),
              const SizedBox(height: SzSpace.s4),
              Text(notice.text, style: SzText.body.copyWith(color: SzColors.textSecondary)),
            ],
          ),
        ),
      ],
    );
  }
}

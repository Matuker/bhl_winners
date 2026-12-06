import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';
import '../../map/sztafeta_map.dart' show SztafetaMap;
import 'resident_sites.dart';
import 'site_detail_screen.dart';

/// Mapa pomocy: ekran startowy mieszkańca. Tylko odczyt.
/// Treść bez Scaffold: powłoka dodaje pasek łączności, nagłówek roli i dolną nawigację.
class ResidentHome extends ConsumerStatefulWidget {
  const ResidentHome({super.key});

  @override
  ConsumerState<ResidentHome> createState() => _ResidentHomeState();
}

class _ResidentHomeState extends ConsumerState<ResidentHome> {
  final Set<SiteKind> _filter = {};
  bool _showMap = true;

  void _open(SiteVM s) => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => SiteDetailScreen(siteId: s.id)),
      );

  @override
  Widget build(BuildContext context) {
    final sitesAsync = ref.watch(sitesProvider);
    final me = ref.watch(myPositionProvider).value;
    final graph = ref.watch(roadGraphProvider);
    final all = sitesAsync.value ?? const <SiteVM>[];
    final visible = visibleSites(all, me, _filter);
    final noPublicSites = all.every((s) => s.kind == SiteKind.warehouse);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(SzSpace.s16, SzSpace.s16, SzSpace.s16, SzSpace.s8),
          child: Row(
            children: [
              Expanded(
                child: Semantics(header: true, child: const Text('Mapa pomocy', style: SzText.title)),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16),
          child: _ViewSwitch(showMap: _showMap, onChanged: (v) => setState(() => _showMap = v)),
        ),
        const SizedBox(height: SzSpace.s8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16),
          child: Row(
            children: [
              for (final k in residentKinds) ...[
                _FilterPill(
                  label: residentFilterLabel(k),
                  icon: siteKindIcon(k),
                  selected: _filter.contains(k),
                  onTap: () => setState(() {
                    if (!_filter.remove(k)) _filter.add(k);
                  }),
                ),
                const SizedBox(width: SzSpace.s8),
              ],
            ],
          ),
        ),
        const SizedBox(height: SzSpace.s8),
        Expanded(
          child: sitesAsync.isLoading && !sitesAsync.hasValue
              ? const SizedBox.shrink()
              : noPublicSites
                  ? const _Empty(
                      title: 'Brak punktów pomocy',
                      text: 'Punkty pojawią się, gdy telefon odbierze dane od sztabu albo od urządzeń w pobliżu.',
                    )
                  : visible.isEmpty
                      ? const _Empty(
                          title: 'Brak punktów w wybranych kategoriach',
                          text: 'Wyłącz część filtrów, żeby zobaczyć więcej punktów.',
                        )
                      : _showMap
                          ? Padding(
                              padding: const EdgeInsets.fromLTRB(SzSpace.s16, 0, SzSpace.s16, SzSpace.s16),
                              child: graph == null
                                  ? const _Empty(
                                      title: 'Mapa offline niedostępna',
                                      text: 'W aplikacji brakuje grafu drogowego. Lista punktów działa w widoku „Lista”.',
                                    )
                                  : ClipRRect(
                                      borderRadius: SzRadius.normalAll,
                                      child: SztafetaMap(
                                        graph: graph,
                                        sites: [for (final v in visible) v.site],
                                        myPosition: me,
                                        onSiteTap: _open,
                                      ),
                                    ),
                            )
                          : _SiteList(sites: visible, onOpen: _open, byDistance: sortedByDistance(visible)),
        ),
      ],
    );
  }
}

class _SiteList extends StatelessWidget {
  const _SiteList({required this.sites, required this.onOpen, required this.byDistance});

  final List<ResidentSite> sites;
  final ValueChanged<SiteVM> onOpen;
  final bool byDistance;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(SzSpace.s16, 0, SzSpace.s16, SzSpace.s16),
      itemCount: sites.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: SzSpace.s8),
      itemBuilder: (context, i) {
        if (i == 0) {
          return Text(
            byDistance
                ? 'Najbliżej mnie: od najbliższego punktu.'
                : 'Brak pozycji telefonu: punkty ułożone alfabetycznie.',
            style: SzText.caption,
          );
        }
        final item = sites[i - 1];
        return _SiteCard(item: item, onTap: () => onOpen(item.site));
      },
    );
  }
}

class _SiteCard extends StatelessWidget {
  const _SiteCard({required this.item, required this.onTap});

  final ResidentSite item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = item.site;
    return Material(
      color: SzColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: SzRadius.normalAll,
        side: const BorderSide(color: SzColors.border, width: SzSize.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: SzSize.touch),
          child: Padding(
            padding: const EdgeInsets.all(SzSpace.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(siteKindIcon(s.kind), size: SzSize.icon, color: SzColors.textSecondary),
                    const SizedBox(width: SzSpace.s12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.name, style: SzText.bodyStrong),
                          Text(
                            item.distanceM == null
                                ? siteKindLabel(s.kind)
                                : '${siteKindLabel(s.kind)} · ${formatDistance(item.distanceM!)}',
                            style: SzText.caption,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: SzSpace.s12),
                Align(alignment: Alignment.centerLeft, child: AvailabilityChip(availability: s.avail)),
                if (s.freePlaces != null) ...[
                  const SizedBox(height: SzSpace.s8),
                  Text('Wolne miejsca: ${s.freePlaces}', style: SzText.bodyStrong),
                ],
                const SizedBox(height: SzSpace.s8),
                if (s.info != null)
                  AgeTag.fromInfo(s.info!)
                else
                  const Text('Brak informacji o stanie', style: SzText.caption),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ViewSwitch extends StatelessWidget {
  const _ViewSwitch({required this.showMap, required this.onChanged});

  final bool showMap;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget seg(String label, IconData icon, bool value) {
      final selected = showMap == value;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          label: label,
          excludeSemantics: true,
          child: Material(
            color: selected ? SzColors.border : SzColors.surface,
            child: InkWell(
              onTap: () => onChanged(value),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: SzSize.touch),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 20, color: selected ? SzColors.accent : SzColors.textSecondary),
                    const SizedBox(width: SzSpace.s8),
                    Flexible(
                      child: Text(
                        label,
                        style: SzText.bodyStrong.copyWith(
                          color: selected ? SzColors.text : SzColors.textSecondary,
                        ),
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

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: SzRadius.normalAll,
        border: Border.all(color: SzColors.border, width: SzSize.border),
      ),
      child: ClipRRect(
        borderRadius: SzRadius.normalAll,
        child: Row(children: [seg('Mapa', Icons.map_outlined, true), seg('Lista', Icons.list_outlined, false)]),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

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
        color: selected ? SzColors.border : SzColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: SzRadius.normalAll,
          side: BorderSide(color: selected ? SzColors.accent : SzColors.border, width: SzSize.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: SzSize.touch),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    selected ? Icons.check : icon,
                    size: 20,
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

class _Empty extends StatelessWidget {
  const _Empty({required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(SzSpace.s24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: SzText.title),
          const SizedBox(height: SzSpace.s8),
          Text(text, style: SzText.body.copyWith(color: SzColors.textSecondary)),
        ],
      ),
    );
  }
}

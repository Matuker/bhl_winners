import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';
import 'free_places_control.dart';

/// Moja placówka (07 §6): stan jednym dotknięciem, ostatni komunikat sztabu, „Czego brakuje” i notatka.
class FacilityHome extends ConsumerStatefulWidget {
  const FacilityHome({super.key});

  @override
  ConsumerState<FacilityHome> createState() => _FacilityHomeState();
}

class _FacilityHomeState extends ConsumerState<FacilityHome> {
  final _note = TextEditingController();
  bool _noteLoaded = false;
  bool _noteDirty = false;

  /// Liczba wolnych miejsc zmieniona, a jeszcze niewysłana (idzie z najbliższym zdarzeniem stanu).
  int? _pendingPlaces;
  SiteVM? _lastSite;

  /// Pole notatki: kilka linii, krótki tekst.
  static const int _noteMinLines = 2;
  static const int _noteMaxLines = 4;
  static const int _noteMaxLength = 200;

  @override
  void dispose() {
    final site = _lastSite;
    if (site != null && _pendingPlaces != null) _save(site);
    _note.dispose();
    super.dispose();
  }

  Future<void> _save(SiteVM site, {Availability? avail, List<Product>? lacking, int? freePlaces}) {
    final a = avail ?? site.avail;
    if (a == null) return Future.value();
    final places = freePlaces ?? _pendingPlaces ?? site.freePlaces;
    _pendingPlaces = null;

    return ref
        .read(appRepositoryProvider)
        .setMyStatus(a, lacking ?? site.lacking, _note.text.trim(), freePlaces: places);
  }

  void _commitPlaces(SiteVM site, int places) {
    // Już wysłane razem z inną zmianą stanu.
    if (_pendingPlaces == null) return;
    _save(site, freePlaces: places);
  }

  Future<void> _saveNote(SiteVM site) async {
    await _save(site);
    if (mounted) setState(() => _noteDirty = false);
  }

  void _toggleLacking(SiteVM site, Product product, bool value) =>
      _save(site, lacking: Product.values.where((q) => q == product ? value : site.lacking.contains(q)).toList());

  void _markNoteDirty(String _) {
    if (!_noteDirty) setState(() => _noteDirty = true);
  }

  /// Najnowszy komunikat sztabu albo `null`, gdy jeszcze żadnego nie ma.
  static AnnouncementVM? _latestOf(List<AnnouncementVM>? items) =>
      items == null || items.isEmpty ? null : items.reduce((a, b) => b.info.at.isAfter(a.info.at) ? b : a);

  @override
  Widget build(BuildContext context) {
    // Subskrypcja razem ze stanem placówki: sekcja komunikatu nie dosuwa się klatkę później.
    final latestAnnouncement = ref.watch(announcementsProvider.select((async) => _latestOf(async.value)));
    final site = ref.watch(mySiteProvider).value;
    if (site == null) {
      return const Padding(
        padding: EdgeInsets.all(SzSpace.s24),
        child: Align(
          alignment: Alignment.topLeft,
          child: Text('Brak danych placówki. Poczekaj na nadanie roli przez sztab.', style: SzText.body),
        ),
      );
    }
    if (!_noteLoaded) {
      _note.text = site.note;
      _noteLoaded = true;
    }
    final hasStatus = site.avail != null;
    final hasPlaces = site.kind == SiteKind.shelter || site.kind == SiteKind.hospital;
    _lastSite = site;

    return ListView(
      padding: const EdgeInsets.all(SzSpace.s16),
      children: [
        Semantics(header: true, child: const Text('Moja placówka', style: SzText.headline)),
        const SizedBox(height: SzSpace.s4),
        Text(site.name, style: SzText.caption),
        const SizedBox(height: SzSpace.s16),
        _StatusGrid(
          current: site.avail,
          onSelected: (avail) => _save(site, avail: avail),
        ),
        const SizedBox(height: SzSpace.s8),
        _StatusAge(info: site.info),
        if (latestAnnouncement != null) _LatestAnnouncement(announcement: latestAnnouncement),
        if (hasPlaces) ...[
          const SectionHeader('Wolne miejsca'),
          FreePlacesControl(
            value: site.freePlaces,
            enabled: hasStatus,
            onPending: (places) => _pendingPlaces = places,
            onCommit: (places) => _commitPlaces(site, places),
          ),
        ],
        const SectionHeader('Czego brakuje'),
        if (!hasStatus)
          const Padding(
            padding: EdgeInsets.only(bottom: SzSpace.s8),
            child: Text('Najpierw wybierz stan placówki.', style: SzText.caption),
          ),
        ...Product.values.map(
          (product) => _LackingRow(
            product: product,
            value: site.lacking.contains(product),
            onChanged: hasStatus ? (value) => _toggleLacking(site, product, value) : null,
          ),
        ),
        const SectionHeader('Notatka'),
        TextField(
          controller: _note,
          enabled: hasStatus,
          minLines: _noteMinLines,
          maxLines: _noteMaxLines,
          maxLength: _noteMaxLength,
          style: SzText.body,
          onChanged: _markNoteDirty,
          decoration: const InputDecoration(hintText: 'np. wejście od strony SOR'),
        ),
        if (_noteDirty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => _saveNote(site),
              icon: const Icon(Icons.save_outlined, size: SzSize.iconSmall),
              label: const Text('Zapisz notatkę'),
            ),
          ),
      ],
    );
  }
}

/// Cztery duże przyciski stanu w siatce 2 × 2; w rzędzie mają równą wysokość.
class _StatusGrid extends StatelessWidget {
  const _StatusGrid({required this.current, required this.onSelected});

  final Availability? current;
  final ValueChanged<Availability> onSelected;

  static const List<List<Availability>> _rows = [
    [Availability.open, Availability.limited],
    [Availability.full, Availability.closed],
  ];

  @override
  Widget build(BuildContext context) => Column(
    spacing: SzSpace.s8,
    children: _rows
        .map(
          (row) => IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: SzSpace.s8,
              children: row
                  .map(
                    (avail) => Expanded(
                      child: _StatusButton(avail: avail, selected: avail == current, onTap: () => onSelected(avail)),
                    ),
                  )
                  .toList(),
            ),
          ),
        )
        .toList(),
  );
}

/// Przycisk stanu placówki. Aktualny stan: wyższa powierzchnia ([SzColors.surfaceRaised]),
/// ramka 2 dp w kolorze stanu i słowo „Aktualny stan” (nie tylko kolor).
class _StatusButton extends StatelessWidget {
  const _StatusButton({required this.avail, required this.selected, required this.onTap});

  final Availability avail;
  final bool selected;
  final VoidCallback onTap;

  /// Duży cel dotyku: główna akcja ekranu startowego placówki.
  static const double _minHeight = 88;

  @override
  Widget build(BuildContext context) {
    final color = availabilityColor(avail);
    final side = selected
        ? BorderSide(color: color, width: SzSize.borderSelected)
        : const BorderSide(color: SzColors.border, width: SzSize.border);

    return Semantics(
      button: true,
      selected: selected,
      label: availabilityLabel(avail),
      onTap: onTap,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _minHeight),
        child: Material(
          color: selected ? SzColors.surfaceRaised : SzColors.surface,
          shape: RoundedRectangleBorder(borderRadius: SzRadius.normalAll, side: side),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(SzSpace.s12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(availabilityIcon(avail), size: SzSize.icon, color: color),
                      if (selected) ...[
                        const SizedBox(width: SzSpace.s8),
                        const Expanded(
                          child: Text('Aktualny stan', style: SzText.labelStrong, textAlign: TextAlign.end),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: SzSpace.s8),
                  Text(availabilityLabel(avail), style: SzText.bodyStrong),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Wiek i źródło ostatniej zmiany stanu albo informacja, że stanu jeszcze nie podano.
class _StatusAge extends StatelessWidget {
  const _StatusAge({required this.info});

  final InfoVM? info;

  @override
  Widget build(BuildContext context) {
    final info = this.info;
    if (info == null) return const Text('Stan nie był jeszcze podany.', style: SzText.caption);

    return Wrap(
      spacing: SzSpace.s8,
      runSpacing: SzSpace.s4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text('Zmiana stanu:', style: SzText.caption),
        AgeTag.fromInfo(info),
      ],
    );
  }
}

/// Najnowszy komunikat sztabu (pełna lista w zakładce „Komunikaty”). Alarm: ikona, słowo „Alarm”,
/// ramka w kolorze krytycznym i wyższa powierzchnia. Pod treścią wiek, źródło i autor.
class _LatestAnnouncement extends StatelessWidget {
  const _LatestAnnouncement({required this.announcement});

  final AnnouncementVM announcement;

  /// Słowo „Alarm” w kolorze krytycznym (jak na ekranie komunikatów).
  static final TextStyle _alarmStyle = SzText.labelStrong.copyWith(color: SzColors.critical);

  @override
  Widget build(BuildContext context) {
    final alarm = announcement.alarm;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Ostatni komunikat sztabu'),
        Surface(
          tone: alarm ? SurfaceTone.raised : SurfaceTone.base,
          borderColor: alarm ? SzColors.critical : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (alarm) ...[
                Row(
                  children: [
                    const Icon(Icons.report_outlined, size: SzSize.icon, color: SzColors.critical),
                    const SizedBox(width: SzSpace.s8),
                    Text('Alarm', style: _alarmStyle),
                  ],
                ),
                const SizedBox(height: SzSpace.s8),
              ],
              Text(announcement.text, style: alarm ? SzText.bodyStrong : SzText.body),
              const SizedBox(height: SzSpace.s8),
              Wrap(
                spacing: SzSpace.s4,
                runSpacing: SzSpace.s4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AgeTag.fromInfo(announcement.info),
                  Text('· ${announcement.info.authorLabel}', style: SzText.caption),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Wiersz „Czego brakuje”: ikona produktu, nazwa i przełącznik; cały wiersz jest celem dotyku.
class _LackingRow extends StatelessWidget {
  const _LackingRow({required this.product, required this.value, required this.onChanged});

  final Product product;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;

    return Semantics(
      toggled: value,
      enabled: onChanged != null,
      label: 'Brakuje: ${productLabel(product)}',
      onTap: onChanged == null ? null : () => onChanged(!value),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: SzRadius.normalAll,
        onTap: onChanged == null ? null : () => onChanged(!value),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: SzSize.touch),
          child: Row(
            children: [
              Icon(productIcon(product), size: SzSize.icon, color: SzColors.textSecondary),
              const SizedBox(width: SzSpace.s16),
              Expanded(child: Text(productLabel(product), style: SzText.body)),
              Switch(value: value, onChanged: onChanged),
            ],
          ),
        ),
      ),
    );
  }
}

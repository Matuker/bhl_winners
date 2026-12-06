import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';
import 'free_places_control.dart';

/// Moja placówka (07 §6): stan jednym dotknięciem, „Czego brakuje” i notatka.
class FacilityHome extends ConsumerStatefulWidget {
  const FacilityHome({super.key});

  @override
  ConsumerState<FacilityHome> createState() => _FacilityHomeState();
}

class _FacilityHomeState extends ConsumerState<FacilityHome> {
  final _note = TextEditingController();
  bool _noteLoaded = false;
  bool _noteDirty = false;
  int? _pendingPlaces; // liczba wolnych miejsc zmieniona, a jeszcze niewysłana
  SiteVM? _lastSite;

  @override
  void dispose() {
    final s = _lastSite;
    if (s != null && _pendingPlaces != null) _save(s);
    _note.dispose();
    super.dispose();
  }

  Future<void> _save(SiteVM site, {Availability? avail, List<Product>? lacking, int? freePlaces}) {
    final a = avail ?? site.avail;
    if (a == null) return Future.value();
    final places = freePlaces ?? _pendingPlaces ?? site.freePlaces;
    _pendingPlaces = null; // oczekująca liczba idzie razem z tym zdarzeniem
    return ref.read(appRepositoryProvider).setMyStatus(a, lacking ?? site.lacking, _note.text.trim(), freePlaces: places);
  }

  @override
  Widget build(BuildContext context) {
    final site = ref.watch(mySiteProvider).value;
    _lastSite = site;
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

    return ListView(
      padding: const EdgeInsets.all(SzSpace.s16),
      children: [
        const Text('Moja placówka', style: SzText.headline),
        const SizedBox(height: SzSpace.s4),
        Text(site.name, style: SzText.caption),
        const SizedBox(height: SzSpace.s16),
        Row(children: [
          Expanded(child: _StatusButton(avail: Availability.open, current: site.avail, onTap: () => _save(site, avail: Availability.open))),
          const SizedBox(width: SzSpace.s8),
          Expanded(child: _StatusButton(avail: Availability.limited, current: site.avail, onTap: () => _save(site, avail: Availability.limited))),
        ]),
        const SizedBox(height: SzSpace.s8),
        Row(children: [
          Expanded(child: _StatusButton(avail: Availability.full, current: site.avail, onTap: () => _save(site, avail: Availability.full))),
          const SizedBox(width: SzSpace.s8),
          Expanded(child: _StatusButton(avail: Availability.closed, current: site.avail, onTap: () => _save(site, avail: Availability.closed))),
        ]),
        const SizedBox(height: SzSpace.s8),
        if (site.info != null)
          AgeTag.fromInfo(site.info!)
        else
          const Text('Stan nie był jeszcze podany.', style: SzText.caption),
        if (site.kind == SiteKind.shelter || site.kind == SiteKind.hospital) ...[
          const _Heading('Wolne miejsca'),
          FreePlacesControl(
            value: site.freePlaces,
            enabled: hasStatus,
            onPending: (n) => _pendingPlaces = n,
            onCommit: (n) {
              if (_pendingPlaces == null) return; // już wysłane razem z inną zmianą
              _save(site, freePlaces: n);
            },
          ),
        ],
        const _Heading('Czego brakuje'),
        if (!hasStatus)
          const Padding(
            padding: EdgeInsets.only(bottom: SzSpace.s8),
            child: Text('Najpierw wybierz stan placówki.', style: SzText.caption),
          ),
        for (final p in Product.values)
          _LackingRow(
            product: p,
            value: site.lacking.contains(p),
            onChanged: hasStatus
                ? (v) => _save(site, lacking: [
                      for (final q in Product.values)
                        if (q == p ? v : site.lacking.contains(q)) q,
                    ])
                : null,
          ),
        const _Heading('Notatka'),
        TextField(
          controller: _note,
          enabled: hasStatus,
          minLines: 2,
          maxLines: 4,
          maxLength: 200,
          style: SzText.body,
          onChanged: (_) {
            if (!_noteDirty) setState(() => _noteDirty = true);
          },
          decoration: const InputDecoration(
            hintText: 'np. wejście od strony SOR',
            border: OutlineInputBorder(),
          ),
        ),
        if (_noteDirty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(SzSize.touch, SzSize.touch)),
              onPressed: () async {
                await _save(site);
                if (mounted) setState(() => _noteDirty = false);
              },
              child: const Text('Zapisz notatkę'),
            ),
          ),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: SzSpace.s24, bottom: SzSpace.s8),
        child: Semantics(header: true, child: Text(title, style: SzText.title)),
      );
}

class _StatusButton extends StatelessWidget {
  const _StatusButton({required this.avail, required this.current, required this.onTap});

  final Availability avail;
  final Availability? current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final selected = avail == current;
    final color = availabilityColor(avail);
    return Semantics(
      button: true,
      selected: selected,
      label: availabilityLabel(avail),
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 88),
        child: Material(
          color: SzColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: SzRadius.normalAll,
            side: BorderSide(color: selected ? color : SzColors.border, width: selected ? 2 : SzSize.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(SzSpace.s12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(availabilityIcon(avail), size: SzSize.icon, color: color),
                  const SizedBox(height: SzSpace.s8),
                  Text(availabilityLabel(avail), style: SzText.bodyStrong),
                  if (selected) const Text('Aktualny stan', style: SzText.caption),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LackingRow extends StatelessWidget {
  const _LackingRow({required this.product, required this.value, required this.onChanged});

  final Product product;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      toggled: value,
      label: 'Brakuje: ${productLabel(product)}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onChanged == null ? null : () => onChanged!(!value),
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

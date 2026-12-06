// Kierowca: szczegóły zadania. Pełne dane zlecenia, historia i wiek oraz źródło każdej informacji
// (07 §6). Nagłówek ekranu wewnętrznego w tokenach zamiast domyślnego AppBar.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';
import 'driver_widgets.dart';

/// Szczegóły zadania z kolejki: ładunek i etap, termin, trasa, kontakt, historia, źródło zlecenia.
class DriverTaskDetails extends ConsumerWidget {
  const DriverTaskDetails({super.key, required this.orderId});

  final int orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(queueProvider.select((q) => q.value?.where((i) => i.orderId == orderId).firstOrNull));

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InnerScreenHeader(
              title: 'Zadanie ${orderCode(orderId)}',
              subtitle: item == null
                  ? null
                  : '${item.qty} × ${productLabel(item.product)} · ${_stageLabel(item.stage)}',
            ),
            Expanded(
              child: item == null
                  ? const Padding(
                      padding: EdgeInsets.all(SzSpace.s16),
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: StateNotice(icon: Icons.inbox_outlined, text: 'Tego zadania nie ma już w kolejce.'),
                      ),
                    )
                  : _TaskDetailsList(item: item),
            ),
          ],
        ),
      ),
    );
  }

  static String _stageLabel(QueueStage stage) => stage == QueueStage.confirmed ? 'do odbioru' : 'odebrano, w drodze';
}

/// Treść szczegółów w sekcjach; każda sekcja to karta bez ramki (odcień) z wierszami informacji.
class _TaskDetailsList extends ConsumerWidget {
  const _TaskDetailsList({required this.item});

  final QueueItemVM item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sites = ref.watch(sitesProvider).value ?? const <SiteVM>[];
    final info = item.info;

    return ListView(
      padding: const EdgeInsets.fromLTRB(SzSpace.s16, 0, SzSpace.s16, SzSpace.s24),
      children: [
        if (item.cancelProposalId != null) ...[
          const SizedBox(height: SzSpace.s16),
          const StateNotice(
            icon: Icons.warning_amber_outlined,
            text: 'Sztab prosi o anulowanie tego zadania. Decyzja w kolejce.',
            color: SzColors.warning,
          ),
        ],
        _Section(
          title: 'Termin',
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(SzSpace.s16, SzSpace.s12, SzSpace.s16, SzSpace.s4),
              child: Countdown(deadline: item.deadline, extraLarge: true),
            ),
            InfoRow(icon: urgencyIcon(item.urgency), label: 'Pilność', value: urgencyLabel(item.urgency)),
          ],
        ),
        _Section(
          title: 'Zlecenie',
          children: [
            InfoRow(
              icon: productIcon(item.product),
              label: 'Ładunek',
              value: '${item.qty} × ${productLabel(item.product)} (${productUnit(item.product)})',
              footer: AgeTag.fromInfo(info),
            ),
            InfoRow(
              icon: Icons.flag_outlined,
              label: 'Etap',
              value: item.stage == QueueStage.confirmed ? 'Do odbioru' : 'Odebrano, w drodze',
              footer: AgeTag.fromInfo(info),
            ),
          ],
        ),
        _Section(
          title: 'Trasa',
          children: [
            _SiteRow(label: 'Skąd', site: item.from, sites: sites),
            _SiteRow(label: 'Dokąd', site: item.to, sites: sites),
          ],
        ),
        if (item.contact.isNotEmpty)
          _Section(
            title: 'Kontakt',
            children: [
              InfoRow(icon: Icons.call_outlined, label: 'Kontakt', value: item.contact, footer: AgeTag.fromInfo(info)),
            ],
          ),
        if (item.history.isNotEmpty)
          _Section(
            title: 'Historia',
            children: [for (final entry in item.history) _HistoryRow(entry: entry)],
          ),
        _Section(
          title: 'Źródło',
          children: [
            InfoRow(
              icon: Icons.source_outlined,
              label: 'Zlecenie przekazał',
              value: info.authorLabel,
              footer: AgeTag.fromInfo(info),
            ),
          ],
        ),
      ],
    );
  }
}

/// Sekcja szczegółów: nagłówek (wcięcie daje lista) i karta w odcieniu powierzchni z wierszami.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title),
        Surface(
          padding: const EdgeInsets.symmetric(vertical: SzSpace.s4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      ],
    );
  }
}

/// Miejsce odbioru lub dostawy: rodzaj, dostępność (gdy znana) i wiek tej informacji.
class _SiteRow extends StatelessWidget {
  const _SiteRow({required this.label, required this.site, required this.sites});

  final String label;
  final SiteRef site;
  final List<SiteVM> sites;

  @override
  Widget build(BuildContext context) {
    final known = sites.where((s) => s.id == site.id).firstOrNull;
    final avail = known?.avail;
    final info = known?.info;

    return InfoRow(
      icon: known == null ? Icons.place_outlined : siteKindIcon(known.kind),
      label: label,
      value: avail == null ? site.name : '${site.name} · ${availabilityLabel(avail)}',
      footer: info == null ? null : AgeTag.fromInfo(info),
    );
  }
}

/// Wpis historii zlecenia: co się stało, kiedy i którą drogą dotarło.
class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.entry});

  final HistoryEntryVM entry;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: SzSize.touch),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16, vertical: SzSpace.s12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(entry.text, style: SzText.body),
            const SizedBox(height: SzSpace.s4),
            AgeTag.fromInfo(entry.info),
          ],
        ),
      ),
    );
  }
}

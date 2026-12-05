// Kierowca: szczegóły zadania. Pełne dane zlecenia; wiek i źródło każdej informacji.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';
import 'driver_widgets.dart';

class DriverTaskDetails extends ConsumerWidget {
  const DriverTaskDetails({super.key, required this.orderId});

  final int orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(queueProvider).value ?? const <QueueItemVM>[];
    final sites = ref.watch(sitesProvider).value ?? const <SiteVM>[];
    final item = queue.where((q) => q.orderId == orderId).firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Text('Zadanie ${orderCode(orderId)}', style: SzText.title),
        backgroundColor: SzColors.background,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: item == null
          ? const Padding(
              padding: EdgeInsets.all(SzSpace.s16),
              child: StateNotice(icon: Icons.inbox_outlined, text: 'Tego zadania nie ma już w kolejce.'),
            )
          : ListView(
              padding: const EdgeInsets.symmetric(vertical: SzSpace.s8),
              children: [
                InfoRow(
                  icon: productIcon(item.product),
                  label: 'Ładunek',
                  value: '${item.qty} × ${productLabel(item.product)} (${productUnit(item.product)})',
                  footer: AgeTag.fromInfo(item.info),
                ),
                InfoRow(
                  icon: Icons.flag_outlined,
                  label: 'Etap',
                  value: item.stage == QueueStage.confirmed ? 'Do odbioru' : 'Odebrano, w drodze',
                  footer: AgeTag.fromInfo(item.info),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: SzSpace.s16),
                  child: Divider(color: SzColors.border, height: 1),
                ),
                InfoRow(
                  icon: Icons.timer_outlined,
                  label: 'Termin',
                  value: '',
                  footer: Countdown(deadline: item.deadline),
                ),
                InfoRow(
                  icon: urgencyIcon(item.urgency),
                  label: 'Pilność',
                  value: urgencyLabel(item.urgency),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: SzSpace.s16),
                  child: Divider(color: SzColors.border, height: 1),
                ),
                _siteRow('Skąd', item.from, sites),
                _siteRow('Dokąd', item.to, sites),
                if (item.contact.isNotEmpty)
                  InfoRow(
                    icon: Icons.call_outlined,
                    label: 'Kontakt',
                    value: item.contact,
                    footer: AgeTag.fromInfo(item.info),
                  ),
                if (item.cancelProposalId != null)
                  const InfoRow(
                    icon: Icons.warning_amber_outlined,
                    label: 'Uwaga',
                    value: 'Sztab prosi o anulowanie tego zadania. Decyzja w kolejce.',
                  ),
                InfoRow(
                  icon: Icons.source_outlined,
                  label: 'Zlecenie przekazał',
                  value: item.info.authorLabel,
                  footer: AgeTag.fromInfo(item.info),
                ),
              ],
            ),
    );
  }

  Widget _siteRow(String label, SiteRef ref, List<SiteVM> sites) {
    final site = sites.where((s) => s.id == ref.id).firstOrNull;
    final avail = site?.avail;
    final value = site == null || avail == null ? ref.name : '${ref.name} · ${availabilityLabel(avail)}';
    return InfoRow(
      icon: site == null ? Icons.place_outlined : siteKindIcon(site.kind),
      label: label,
      value: value,
      footer: site?.info == null ? null : AgeTag.fromInfo(site!.info!),
    );
  }
}

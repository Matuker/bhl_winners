import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';

/// Komunikaty sztabu: lista z wiekiem, alarmy na górze i wyróżnione. Tylko odczyt.
/// Zakładka mieszkańca i placówki (treść bez Scaffold: ramę daje powłoka).
class AnnouncementsScreen extends ConsumerWidget {
  const AnnouncementsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(announcementsProvider);
    final items = [...(async.value ?? const <AnnouncementVM>[])]
      ..sort((a, b) {
        if (a.alarm != b.alarm) return a.alarm ? -1 : 1;

        return b.info.at.compareTo(a.info.at);
      });
    final loading = async.isLoading && !async.hasValue;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(SzSpace.s16, SzSpace.s16, SzSpace.s16, SzSpace.s8),
          child: Semantics(header: true, child: const Text('Komunikaty sztabu', style: SzText.title)),
        ),
        Expanded(
          child: switch ((items.isEmpty, loading)) {
            (true, true) => const SizedBox.shrink(),
            (true, false) => const Padding(
              padding: EdgeInsets.all(SzSpace.s16),
              child: Align(
                alignment: Alignment.topCenter,
                child: StateNotice(
                  icon: Icons.campaign_outlined,
                  text: 'Brak komunikatów sztabu. Pojawią się tutaj, gdy telefon je odbierze.',
                ),
              ),
            ),
            (false, _) => ListView.separated(
              padding: const EdgeInsets.fromLTRB(SzSpace.s16, SzSpace.s8, SzSpace.s16, SzSpace.s16),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: SzSpace.s8),
              itemBuilder: (_, index) => _AnnouncementCard(item: items[index]),
            ),
          },
        ),
      ],
    );
  }
}

/// Komunikat na karcie bez ramki. Alarm: wyższy odcień, pasek w kolorze krytycznym przy lewej
/// krawędzi, ikona i słowo „Alarm” (kolor nie jest jedynym nośnikiem), treść pogrubiona.
/// Pod treścią autor i wiek informacji.
class _AnnouncementCard extends StatelessWidget {
  const _AnnouncementCard({required this.item});

  final AnnouncementVM item;

  /// Szerokość paska alarmu przy lewej krawędzi.
  static const double _alarmStripe = SzSpace.s4;

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.all(SzSpace.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (item.alarm) ...[
            Row(
              children: [
                const Icon(Icons.report_outlined, size: SzSize.icon, color: SzColors.critical),
                const SizedBox(width: SzSpace.s8),
                Text('Alarm', style: SzText.bodyStrong.copyWith(color: SzColors.critical)),
              ],
            ),
            const SizedBox(height: SzSpace.s8),
          ],
          Text(item.text, style: item.alarm ? SzText.bodyStrong : SzText.body),
          const SizedBox(height: SzSpace.s12),
          Wrap(
            spacing: SzSpace.s16,
            runSpacing: SzSpace.s4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(item.info.authorLabel, style: SzText.caption),
              AgeTag.fromInfo(item.info),
            ],
          ),
        ],
      ),
    );

    if (!item.alarm) return Surface(padding: EdgeInsets.zero, child: content);

    return ClipRRect(
      borderRadius: SzRadius.normalAll,
      child: ColoredBox(
        color: SzColors.surfaceRaised,
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.only(left: _alarmStripe),
              child: content,
            ),
            const Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: _alarmStripe,
              child: ColoredBox(color: SzColors.critical),
            ),
          ],
        ),
      ),
    );
  }
}

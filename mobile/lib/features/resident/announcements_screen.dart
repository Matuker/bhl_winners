import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';

/// Komunikaty sztabu: lista z wiekiem, alarmy na górze i wyróżnione. Tylko odczyt.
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(SzSpace.s16, SzSpace.s16, SzSpace.s16, SzSpace.s8),
          child: Semantics(header: true, child: const Text('Komunikaty sztabu', style: SzText.title)),
        ),
        Expanded(
          child: items.isEmpty
              ? (async.isLoading && !async.hasValue
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.all(SzSpace.s24),
                      child: Text(
                        'Brak komunikatów sztabu. Pojawią się tutaj, gdy telefon je odbierze.',
                        style: SzText.body.copyWith(color: SzColors.textSecondary),
                      ),
                    ))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(SzSpace.s16, 0, SzSpace.s16, SzSpace.s16),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: SzSpace.s8),
                  itemBuilder: (_, i) => _AnnouncementCard(item: items[i]),
                ),
        ),
      ],
    );
  }
}

class _AnnouncementCard extends StatelessWidget {
  const _AnnouncementCard({required this.item});

  final AnnouncementVM item;

  @override
  Widget build(BuildContext context) {
    return Surface(
      borderColor: item.alarm ? SzColors.critical : SzColors.border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (item.alarm) ...[
            const Row(
              children: [
                Icon(Icons.report_outlined, size: SzSize.icon, color: SzColors.critical),
                SizedBox(width: SzSpace.s8),
                Text('Alarm', style: TextStyle(
                  fontFamily: SzText.family,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: SzColors.critical,
                )),
              ],
            ),
            const SizedBox(height: SzSpace.s8),
          ],
          Text(item.text, style: item.alarm ? SzText.bodyStrong : SzText.body),
          const SizedBox(height: SzSpace.s12),
          Text(item.info.authorLabel, style: SzText.caption),
          AgeTag.fromInfo(item.info),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';

/// Aktywacja demo (tylko build demo): tożsamości ze scenariusza. Wybór aktywuje urządzenie
/// i wraca na ekran startowy, który pokazuje już ekran nadanej roli.
class DemoActivationScreen extends ConsumerWidget {
  const DemoActivationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(identityServiceProvider);
    final items = service.demoIdentities;

    return Scaffold(
      appBar: AppBar(title: const Text('Aktywacja demo')),
      body: items.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(SzSpace.s24),
              child: Text('Brak tożsamości w scenariuszu demo.', style: SzText.body),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(SzSpace.s16),
              itemCount: items.length + 1,
              separatorBuilder: (_, _) => const SizedBox(height: SzSpace.s8),
              itemBuilder: (context, i) {
                if (i == 0) {
                  return const Text(
                    'Wybierz tożsamość ze scenariusza. Zastępuje rejestrację przy przygotowaniu telefonów do pokazu.',
                    style: SzText.caption,
                  );
                }
                final who = items[i - 1];
                return _IdentityTile(
                  who: who,
                  onTap: () async {
                    await service.activateDemo(who);
                    if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                  },
                );
              },
            ),
    );
  }
}

class _IdentityTile extends StatelessWidget {
  const _IdentityTile({required this.who, required this.onTap});

  final DemoIdentity who;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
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
            padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16, vertical: SzSpace.s12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(who.name, style: SzText.bodyStrong),
                Text(roleLabel(who.role), style: SzText.caption),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

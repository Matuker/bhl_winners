import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';

/// Aktywacja demo (tylko build demo): tożsamości ze scenariusza, pogrupowane według roli. Wybór aktywuje
/// urządzenie i wraca na ekran startowy, który pokazuje już ekran nadanej roli.
class DemoActivationScreen extends ConsumerWidget {
  const DemoActivationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(identityServiceProvider);
    final items = service.demoIdentities;
    // Kolejność ról jak w scenariuszu (pierwsze wystąpienie).
    final roles = items.map((who) => who.role).toSet();

    return Scaffold(
      appBar: const InnerScreenHeader(title: 'Aktywacja demo'),
      body: items.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(SzSpace.s16),
              child: Text('Brak tożsamości w scenariuszu demo.', style: SzText.body),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(SzSpace.s16, SzSpace.s8, SzSpace.s16, SzSpace.s32),
              children: [
                const Text(
                  'Wybierz tożsamość ze scenariusza. Zastępuje rejestrację przy przygotowaniu telefonów do pokazu.',
                  style: SzText.caption,
                ),
                ...roles.map(
                  (role) => _RoleGroup(
                    role: role,
                    items: items.where((who) => who.role == role).toList(),
                    onSelected: (who) async {
                      await service.activateDemo(who);
                      if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                    },
                  ),
                ),
              ],
            ),
    );
  }
}

/// Grupa tożsamości jednej roli: nagłówek sekcji i kafle.
class _RoleGroup extends StatelessWidget {
  const _RoleGroup({required this.role, required this.items, required this.onSelected});

  final Role role;
  final List<DemoIdentity> items;
  final ValueChanged<DemoIdentity> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(roleLabel(role)),
        ...items.map(
          (who) => Padding(
            padding: const EdgeInsets.only(bottom: SzSpace.s8),
            child: _IdentityTile(who: who, onTap: () => onSelected(who)),
          ),
        ),
      ],
    );
  }
}

/// Dotykowy kafel tożsamości: ikona roli, nazwa i strzałka (rolę podaje nagłówek grupy).
class _IdentityTile extends StatelessWidget {
  const _IdentityTile({required this.who, required this.onTap});

  final DemoIdentity who;
  final VoidCallback onTap;

  static IconData _getRoleIcon(Role role) => switch (role) {
    Role.driver => Icons.local_shipping_outlined,
    Role.facility => Icons.local_hospital_outlined,
    Role.warehouse => Icons.warehouse_outlined,
    Role.resident => Icons.person_outline,
  };

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${who.name}, ${roleLabel(who.role)}',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: SzColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: SzRadius.normalAll,
          side: const BorderSide(color: SzColors.border, width: SzSize.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          highlightColor: SzColors.surfaceRaised,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: SzSize.bigAction),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16, vertical: SzSpace.s12),
              child: Row(
                children: [
                  IconTile(icon: _getRoleIcon(who.role), color: SzColors.textSecondary),
                  const SizedBox(width: SzSpace.s12),
                  Expanded(child: Text(who.name, style: SzText.bodyStrong)),
                  const SizedBox(width: SzSpace.s8),
                  const Icon(Icons.chevron_right, size: SzSize.icon, color: SzColors.textSecondary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../contracts/models.dart';
import 'labels.dart';
import 'tokens.dart';

/// Kim jest to urządzenie i skąd ma rolę, np. „Kierowca K3 · rola nadana przez sztab”.
class RoleHeader extends StatelessWidget {
  const RoleHeader({super.key, required this.identity, this.trailing});

  final Identity identity;

  /// Np. przycisk menu.
  final Widget? trailing;

  /// Pierwszy wiersz.
  static String headline(Identity i) {
    if (i.role == Role.resident) return 'Mieszkaniec · bez nadanej roli';
    final granted = 'rola nadana przez ${i.grantedBy.isEmpty ? 'sztab' : i.grantedBy}';
    final short = switch (i.role) {
      Role.driver => i.name.split(' · ').first,
      Role.warehouse => i.name.replaceFirst('Magazynier ', ''),
      _ => i.name,
    };
    return '${roleLabel(i.role)} $short · $granted';
  }

  /// Drugi wiersz: osoba i organizacja; pusty, gdy nie ma czego dodać.
  static String detail(Identity i) {
    final parts = <String>[
      if (i.role == Role.driver && i.name.contains(' · ')) i.name.split(' · ').skip(1).join(' · '),
      if (i.orgName.isNotEmpty) i.orgName,
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final detailText = detail(identity);
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: SzColors.border, width: SzSize.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16, vertical: SzSpace.s8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(headline(identity), style: SzText.bodyStrong),
                  if (detailText.isNotEmpty) Text(detailText, style: SzText.caption),
                ],
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      ),
    );
  }
}

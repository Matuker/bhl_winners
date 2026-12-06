import 'package:flutter/material.dart';

import '../contracts/models.dart';
import 'labels.dart';
import 'tokens.dart';

/// Kim jest to urządzenie i skąd ma rolę. Dwie linie bez zawijania: nazwa („Kierowca K3 · Marek Wójcik”)
/// i pochodzenie roli („rola nadana przez sztab · SpedPol”). Mieszkaniec: jedna linia.
class RoleHeader extends StatelessWidget {
  const RoleHeader({super.key, required this.identity, this.trailing});

  final Identity identity;

  /// Np. przycisk aktywacji; odpowiada za własny cel dotyku (56 dp) przy prawej krawędzi.
  final Widget? trailing;

  /// Pierwszy wiersz: rola i nazwa.
  static String headline(Identity i) {
    if (i.role == Role.resident) return 'Mieszkaniec · bez nadanej roli';

    final role = roleLabel(i.role);
    if (i.name.isEmpty) return role;
    if (i.name.startsWith(role)) return i.name;

    return i.role == Role.driver ? '$role ${i.name}' : '$role · ${i.name}';
  }

  /// Drugi wiersz: kto nadał rolę i organizacja; pusty dla mieszkańca.
  static String detail(Identity i) {
    if (i.role == Role.resident) return '';

    final granted = 'rola nadana przez ${i.grantedBy.isEmpty ? 'sztab' : i.grantedBy}';

    return i.orgName.isEmpty ? granted : '$granted · ${i.orgName}';
  }

  @override
  Widget build(BuildContext context) {
    final detailText = detail(identity);
    final trailing = this.trailing;

    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: SzColors.border, width: SzSize.border),
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: SzSize.touch),
        child: Row(
          children: [
            const SizedBox(width: SzSpace.s16),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: SzSpace.s4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(headline(identity), style: SzText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                    if (detailText.isNotEmpty)
                      Text(detailText, style: SzText.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ),
            trailing ?? const SizedBox(width: SzSpace.s16),
          ],
        ),
      ),
    );
  }
}

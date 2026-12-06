import 'package:flutter/material.dart';

import 'tokens.dart';

/// Ikona stanu na kwadracie 32 dp w odcieniu raised (pasek łączności, baner odrzucenia).
/// Kolor ikony niesie stan, kształt ikony jego znaczenie.
class IconTile extends StatelessWidget {
  const IconTile({super.key, required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: SzSize.iconTile,
      child: DecoratedBox(
        decoration: BoxDecoration(color: SzColors.surfaceRaised, borderRadius: SzRadius.smallAll),
        child: Icon(icon, size: SzSize.iconSmall, color: color),
      ),
    );
  }
}

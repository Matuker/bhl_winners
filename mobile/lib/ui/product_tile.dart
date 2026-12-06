import 'package:flutter/material.dart';

import '../contracts/models.dart';
import 'labels.dart';
import 'tokens.dart';

/// Kafel produktu: ikona + nazwa. Dotykowy, gdy podano `onTap`.
/// Zaznaczony: tło [SzColors.accentSubtle], ramka akcentu 2 dp i znacznik „check” w miejscu
/// ikony rodzaju (nie tylko kolor). Znacznik nie zabiera szerokości nazwie, więc w wąskiej
/// kolumnie (360 dp, skala tekstu 1,3) nazwa nie łamie się w środku słowa.
class ProductTile extends StatelessWidget {
  const ProductTile({super.key, required this.product, this.selected = false, this.onTap, this.caption});

  final Product product;
  final bool selected;
  final VoidCallback? onTap;

  /// Drobny opis pod nazwą, np. ilość.
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final caption = this.caption;
    final label = productLabel(product);
    final side = selected
        ? const BorderSide(color: SzColors.accent, width: SzSize.borderSelected)
        : const BorderSide(color: SzColors.border, width: SzSize.border);

    return Semantics(
      button: onTap != null,
      selected: selected,
      label: caption == null ? label : '$label, $caption',
      onTap: onTap,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: SzSize.bigAction),
        child: Material(
          color: selected ? SzColors.accentSubtle : SzColors.surface,
          shape: RoundedRectangleBorder(borderRadius: SzRadius.normalAll, side: side),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(SzSpace.s12),
              child: Row(
                children: [
                  Icon(
                    selected ? Icons.check_circle : productIcon(product),
                    size: SzSize.icon,
                    color: selected ? SzColors.accent : SzColors.text,
                  ),
                  const SizedBox(width: SzSpace.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(label, style: SzText.bodyStrong),
                        if (caption != null) Text(caption, style: SzText.caption),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

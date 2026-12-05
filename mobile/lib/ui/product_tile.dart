import 'package:flutter/material.dart';

import '../contracts/models.dart';
import 'labels.dart';
import 'tokens.dart';

/// Kafel produktu: ikona + nazwa. Dotykowy, gdy podano `onTap`; zaznaczony ma akcent.
class ProductTile extends StatelessWidget {
  const ProductTile({
    super.key,
    required this.product,
    this.selected = false,
    this.onTap,
    this.caption,
  });

  final Product product;
  final bool selected;
  final VoidCallback? onTap;

  /// Drobny opis pod nazwą, np. ilość.
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final borderColor = selected ? SzColors.accent : SzColors.border;
    return Semantics(
      button: onTap != null,
      selected: selected,
      label: productLabel(product),
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: SzSize.bigAction),
        child: Material(
          color: SzColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: SzRadius.normalAll,
            side: BorderSide(color: borderColor, width: selected ? 2 : SzSize.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: SzSpace.s12, vertical: SzSpace.s12),
              child: Row(
                children: [
                  Icon(
                    productIcon(product),
                    size: SzSize.icon,
                    color: selected ? SzColors.accent : SzColors.text,
                  ),
                  const SizedBox(width: SzSpace.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(productLabel(product), style: SzText.bodyStrong),
                        if (caption != null) Text(caption!, style: SzText.caption),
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

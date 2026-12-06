import 'package:flutter/material.dart';

import 'tokens.dart';

/// Opcja jednokrotnego wyboru (tryb energii, motyw). Zaznaczona: tło [SzColors.accentSubtle],
/// ramka akcentu 2 dp i pełne kółko (kształt ikony, nie tylko kolor).
class ChoiceOption extends StatelessWidget {
  const ChoiceOption({
    super.key,
    required this.group,
    required this.label,
    this.detail,
    required this.selected,
    required this.onTap,
  });

  /// Nazwa grupy dla czytników ekranu („Tryb energii: Normalny”).
  final String group;
  final String label;
  final String? detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final side = selected
        ? const BorderSide(color: SzColors.accent, width: SzSize.borderSelected)
        : const BorderSide(color: SzColors.border, width: SzSize.border);

    return Semantics(
      button: true,
      selected: selected,
      label: '$group: $label',
      excludeSemantics: true,
      child: Material(
        color: selected ? SzColors.accentSubtle : SzColors.surface,
        shape: RoundedRectangleBorder(borderRadius: SzRadius.normalAll, side: side),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: SzSize.touch),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16, vertical: SzSpace.s12),
              child: Row(
                children: [
                  Icon(
                    selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                    size: SzSize.icon,
                    color: selected ? SzColors.accent : SzColors.textSecondary,
                  ),
                  const SizedBox(width: SzSpace.s16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: SzText.bodyStrong),
                        if (detail != null) Text(detail!, style: SzText.caption),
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

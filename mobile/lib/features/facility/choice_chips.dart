import 'package:flutter/material.dart';

import '../../ui/ui.dart';
import 'urgency_rule.dart';

/// Wybór „Na ile wystarczy?”: 1 h, 2 h, 6 h, 12 h, 24 h jako jeden rząd równych segmentów
/// (cel dotyku min. 56 dp). Zaznaczony segment: tło [SzColors.accentSubtle], ramka akcentu 2 dp
/// i znacznik „check”, więc kolor nie jest jedynym nośnikiem.
/// Z `allowClear` ponowne dotknięcie zaznaczonej wartości cofa wybór.
class LastsChooser extends StatelessWidget {
  const LastsChooser({super.key, required this.selected, required this.onChanged, this.allowClear = false});

  final int? selected;
  final ValueChanged<int?> onChanged;
  final bool allowClear;

  @override
  Widget build(BuildContext context) => Row(
    spacing: SzSpace.s8,
    children: lastsOptions
        .map(
          (minutes) => Expanded(
            child: _Segment(
              label: lastsLabel(minutes),
              selected: selected == minutes,
              onTap: () => onChanged(selected == minutes && allowClear ? null : minutes),
            ),
          ),
        )
        .toList(),
  );
}

/// Jeden segment wyboru: etykieta na środku, przy zaznaczeniu poprzedzona znacznikiem „check”.
/// Na wąskim ekranie przy dużej skali tekstu treść zmniejsza się zamiast przepełniać segment.
class _Segment extends StatelessWidget {
  const _Segment({required this.label, required this.selected, required this.onTap});

  final String label;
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
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: selected ? SzColors.accentSubtle : SzColors.surface,
        shape: RoundedRectangleBorder(borderRadius: SzRadius.normalAll, side: side),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: SzSize.touch),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: SzSpace.s4),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (selected) ...[
                        const Icon(Icons.check, size: SzSize.iconSmall, color: SzColors.accent),
                        const SizedBox(width: SzSpace.s4),
                      ],
                      Text(label, style: SzText.bodyStrong),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Przycisk − / + o celu dotyku 56 dp. Wyłączony ma przygaszoną ikonę i zwykłą ramkę
/// (zamiast przezroczystości), jak [BigActionButton].
class StepButton extends StatelessWidget {
  const StepButton({super.key, required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;

    return Semantics(
      button: true,
      enabled: enabled,
      label: tooltip,
      onTap: onPressed,
      excludeSemantics: true,
      child: Material(
        color: SzColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: SzRadius.normalAll,
          side: BorderSide(color: enabled ? SzColors.borderStrong : SzColors.border, width: SzSize.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox.square(
            dimension: SzSize.touch,
            child: Icon(icon, size: SzSize.icon, color: enabled ? SzColors.text : SzColors.textDim),
          ),
        ),
      ),
    );
  }
}

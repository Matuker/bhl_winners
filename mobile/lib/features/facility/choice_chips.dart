import 'package:flutter/material.dart';

import '../../ui/ui.dart';
import 'urgency_rule.dart';

/// Wybór „Na ile wystarczy?”: 1 h, 2 h, 6 h, 12 h, 24 h. Cele dotyku min. 56 dp.
/// Z `allowClear` ponowne dotknięcie zaznaczonej wartości cofa wybór.
class LastsChooser extends StatelessWidget {
  const LastsChooser({super.key, required this.selected, required this.onChanged, this.allowClear = false});

  final int? selected;
  final ValueChanged<int?> onChanged;
  final bool allowClear;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: SzSpace.s8,
      runSpacing: SzSpace.s8,
      children: [
        for (final m in lastsOptions)
          _Chip(
            label: lastsLabel(m),
            selected: selected == m,
            onTap: () => onChanged(selected == m && allowClear ? null : m),
          ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: SzSize.touch, minHeight: SzSize.touch),
        child: Material(
          color: SzColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: SzRadius.normalAll,
            side: BorderSide(color: selected ? SzColors.accent : SzColors.border, width: selected ? 2 : SzSize.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16, vertical: SzSpace.s12),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  style: SzText.bodyStrong.copyWith(color: selected ? SzColors.accent : SzColors.text),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Przycisk − / + o celu dotyku 56 dp.
class StepButton extends StatelessWidget {
  const StepButton({super.key, required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: tooltip,
      excludeSemantics: true,
      child: Opacity(
        opacity: onPressed == null ? 0.4 : 1,
        child: Material(
          color: SzColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: SzRadius.normalAll,
            side: const BorderSide(color: SzColors.border, width: SzSize.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox(
              width: SzSize.touch,
              height: SzSize.touch,
              child: Icon(icon, size: SzSize.icon, color: SzColors.text),
            ),
          ),
        ),
      ),
    );
  }
}

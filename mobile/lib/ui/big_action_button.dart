import 'package:flutter/material.dart';

import 'tokens.dart';

enum BigActionVariant {
  /// Jedna na ekran: jasny przycisk z ciemnym tekstem.
  primary,
  secondary,
  danger,
}

/// Duży przycisk akcji: pełna szerokość, min. 64 dp.
class BigActionButton extends StatelessWidget {
  const BigActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = BigActionVariant.primary,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final BigActionVariant variant;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final (Color bg, Color fg, Color border) = switch (variant) {
      BigActionVariant.primary => (SzColors.primaryButton, SzColors.onPrimaryButton, SzColors.primaryButton),
      BigActionVariant.secondary => (SzColors.surface, SzColors.text, SzColors.border),
      BigActionVariant.danger => (SzColors.critical, SzColors.onPrimaryButton, SzColors.critical),
    };
    final opacity = enabled ? 1.0 : 0.4;

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: Opacity(
        opacity: opacity,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: SzSize.bigAction, minWidth: double.infinity),
          child: Material(
            color: bg,
            shape: RoundedRectangleBorder(
              borderRadius: SzRadius.normalAll,
              side: BorderSide(color: border, width: SzSize.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16, vertical: SzSpace.s12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, color: fg, size: SzSize.icon),
                      const SizedBox(width: SzSpace.s12),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        style: SzText.bodyStrong.copyWith(color: fg, fontSize: 18),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import 'tokens.dart';

enum BigActionVariant {
  /// Jedna na ekran: jasny przycisk z ciemnym tekstem.
  primary,

  /// Drugorzędny: ciemny, z wyraźną ramką.
  secondary,
  danger,
}

/// Duży przycisk akcji: pełna szerokość, min. 64 dp. Wyłączony ma ciemne tło, przygaszony
/// tekst i zwykłą ramkę (zamiast przezroczystości), więc nadal czytelnie mówi, co zrobi.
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

  /// Etykieta większa od treści: przycisk to główny element dolnej części ekranu.
  static const double _labelSize = 18;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final icon = this.icon;
    final (Color background, Color foreground, Color border) = enabled
        ? switch (variant) {
            BigActionVariant.primary => (SzColors.primaryButton, SzColors.onPrimaryButton, SzColors.primaryButton),
            BigActionVariant.secondary => (SzColors.surface, SzColors.text, SzColors.borderStrong),
            BigActionVariant.danger => (SzColors.critical, SzColors.onPrimaryButton, SzColors.critical),
          }
        : (SzColors.surface, SzColors.textDim, SzColors.border);

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: SzSize.bigAction, minWidth: double.infinity),
        child: Material(
          color: background,
          shape: RoundedRectangleBorder(
            borderRadius: SzRadius.normalAll,
            side: BorderSide(color: border, width: SzSize.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            // Bez rozbryzgu niezależnie od motywu (jak w motywie aplikacji): stan niesie kolor.
            splashFactory: NoSplash.splashFactory,
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16, vertical: SzSpace.s12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, color: foreground, size: SzSize.icon),
                    const SizedBox(width: SzSpace.s12),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: SzText.bodyStrong.copyWith(color: foreground, fontSize: _labelSize),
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

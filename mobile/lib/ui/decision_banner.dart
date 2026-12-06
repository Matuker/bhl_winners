// Decyzja z dwoma przyciskami (propozycja, objazd, pytanie o utrudnienie) i komunikat stanu.
// Przeniesione z features/driver/driver_widgets.dart; nazwy typów bez zmian (szukają ich testy).

import 'package:flutter/material.dart';

import '../contracts/models.dart';
import 'age_tag.dart';
import 'surface.dart';
import 'tokens.dart';

/// Przycisk decyzji do ustawienia obok siebie. Wybór pozytywny ([emphasized]) to jasny przycisk
/// główny 64 dp, negatywny to drugorzędny z ramką. Tekst zawija się zamiast się ucinać.
class ChoiceButton extends StatelessWidget {
  const ChoiceButton({super.key, required this.label, required this.onPressed, this.emphasized = false});

  final String label;
  final VoidCallback onPressed;

  /// Wybór pozytywny: jasny przycisk główny (min. 64 dp). Pozostałe: drugorzędny (min. 56 dp).
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final (Color background, Color foreground, Color border) = emphasized
        ? (SzColors.primaryButton, SzColors.onPrimaryButton, SzColors.primaryButton)
        : (Colors.transparent, SzColors.text, SzColors.borderStrong);

    return Semantics(
      button: true,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: emphasized ? SzSize.bigAction : SzSize.touch),
        child: Material(
          color: background,
          shape: RoundedRectangleBorder(
            borderRadius: SzRadius.normalAll,
            side: BorderSide(color: border, width: SzSize.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: SzSpace.s8, vertical: SzSpace.s12),
              child: Center(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: SzText.bodyStrong.copyWith(color: foreground),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dwa przyciski decyzji w jednym rzędzie: pozytywny (jasny) po lewej, negatywny obok.
class ChoiceRow extends StatelessWidget {
  const ChoiceRow({
    super.key,
    required this.positiveLabel,
    required this.onPositive,
    required this.negativeLabel,
    required this.onNegative,
  });

  final String positiveLabel;
  final VoidCallback onPositive;
  final String negativeLabel;
  final VoidCallback onNegative;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ChoiceButton(label: positiveLabel, onPressed: onPositive, emphasized: true),
          ),
          const SizedBox(width: SzSpace.s8),
          Expanded(
            child: ChoiceButton(label: negativeLabel, onPressed: onNegative),
          ),
        ],
      ),
    );
  }
}

/// Baner z decyzją: tytuł, opis, uzasadnienie („Dlaczego: …”), wiek i źródło, dwa przyciski.
/// Wyróżniony odcieniem i ramką akcentu: na ekranie dominuje decyzja.
class DecisionBanner extends StatelessWidget {
  const DecisionBanner({
    super.key,
    required this.icon,
    required this.title,
    this.detail = '',
    this.why,
    this.info,
    required this.positiveLabel,
    required this.onPositive,
    required this.negativeLabel,
    required this.onNegative,
  });

  final IconData icon;
  final String title;
  final String detail;

  /// Uzasadnienie decyzji sztabu; osobna linia „Dlaczego: …”. Brak albo pusty = bez linii.
  final String? why;
  final InfoVM? info;
  final String positiveLabel;
  final VoidCallback onPositive;
  final String negativeLabel;
  final VoidCallback onNegative;

  @override
  Widget build(BuildContext context) {
    final why = this.why;
    final info = this.info;

    return Surface(
      tone: SurfaceTone.raised,
      borderColor: SzColors.accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: SzSize.icon, color: SzColors.accent),
              const SizedBox(width: SzSpace.s12),
              Expanded(
                child: Semantics(header: true, child: Text(title, style: SzText.title)),
              ),
            ],
          ),
          if (detail.isNotEmpty) ...[
            const SizedBox(height: SzSpace.s8),
            Text(detail, style: SzText.body.copyWith(color: SzColors.textSecondary)),
          ],
          if (why != null && why.isNotEmpty) ...[const SizedBox(height: SzSpace.s12), _WhyLine(text: why)],
          if (info != null) ...[const SizedBox(height: SzSpace.s8), AgeTag.fromInfo(info)],
          const SizedBox(height: SzSpace.s16),
          ChoiceRow(
            positiveLabel: positiveLabel,
            onPositive: onPositive,
            negativeLabel: negativeLabel,
            onNegative: onNegative,
          ),
        ],
      ),
    );
  }
}

/// Linia „Dlaczego: …” z ikoną informacji.
class _WhyLine extends StatelessWidget {
  const _WhyLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline, size: SzSize.iconSmall, color: SzColors.accent),
        const SizedBox(width: SzSpace.s8),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Dlaczego: ', style: SzText.bodyStrong),
                TextSpan(text: text, style: SzText.body),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Komunikat stanu (pusta kolejka, brak GPS, brak trasy): ikona i tekst, bez ozdób.
class StateNotice extends StatelessWidget {
  const StateNotice({super.key, required this.icon, required this.text, this.color = SzColors.textSecondary});

  final IconData icon;
  final String text;

  /// Kolor ikony (stan); tekst zawsze zwykły.
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Surface(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: SzSize.icon, color: color),
          const SizedBox(width: SzSpace.s12),
          Expanded(child: Text(text, style: SzText.body)),
        ],
      ),
    );
  }
}

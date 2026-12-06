import 'package:flutter/material.dart';

import 'tokens.dart';

/// Nagłówek ekranu wewnętrznego (otwieranego z powłoki): przycisk „Wstecz” 56 dp, tytuł
/// [SzText.title] i opcjonalny podtytuł, linia 1 px pod spodem. Jeden wzór zamiast domyślnego
/// `AppBar`: działa w slocie `Scaffold.appBar` i jako pierwszy element treści ekranu.
class InnerScreenHeader extends StatelessWidget implements PreferredSizeWidget {
  const InnerScreenHeader({super.key, required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  /// Wysokość bez podtytułu: cel dotyku „Wstecz” i odstęp.
  static const double _height = SzSize.touch + SzSpace.s8;

  /// Wysokość z podtytułem (zapas na skalę tekstu 1,3).
  static const double _heightWithSubtitle = 80;

  @override
  Size get preferredSize => Size.fromHeight(subtitle == null ? _height : _heightWithSubtitle);

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    final canPop = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;

    return SafeArea(
      bottom: false,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: SzColors.background,
          border: Border(
            bottom: BorderSide(color: SzColors.border, width: SzSize.border),
          ),
        ),
        child: SizedBox(
          height: preferredSize.height,
          child: Row(
            children: [
              if (canPop)
                // Standardowy BackButton: systemowa etykieta dostępności i zgodność z `tester.pageBack()`.
                SizedBox.square(
                  dimension: SzSize.touch,
                  child: BackButton(
                    color: SzColors.text,
                    style: IconButton.styleFrom(
                      splashFactory: NoSplash.splashFactory,
                      minimumSize: const Size.square(SzSize.touch),
                    ),
                  ),
                )
              else
                const SizedBox(width: SzSpace.s16),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(title, style: SzText.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    if (subtitle != null)
                      Text(subtitle, style: SzText.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const SizedBox(width: SzSpace.s16),
            ],
          ),
        ),
      ),
    );
  }
}

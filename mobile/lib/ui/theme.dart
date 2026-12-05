// Motyw: ciemny, jedyny. Płaskie powierzchnie, obramowanie 1 px, bez cieni.

import 'package:flutter/material.dart';

import 'tokens.dart';

ThemeData buildSztafetaTheme() {
  const scheme = ColorScheme.dark(
    primary: SzColors.accent,
    onPrimary: SzColors.background,
    secondary: SzColors.accent,
    onSecondary: SzColors.background,
    surface: SzColors.surface,
    onSurface: SzColors.text,
    error: SzColors.critical,
    onError: SzColors.background,
    outline: SzColors.border,
    outlineVariant: SzColors.border,
    surfaceTint: Colors.transparent,
    shadow: Colors.transparent,
  );

  const textTheme = TextTheme(
    displayLarge: SzText.display,
    displayMedium: SzText.display,
    displaySmall: SzText.number,
    headlineLarge: SzText.headline,
    headlineMedium: SzText.headline,
    headlineSmall: SzText.headline,
    titleLarge: SzText.title,
    titleMedium: SzText.bodyStrong,
    titleSmall: SzText.label,
    bodyLarge: SzText.body,
    bodyMedium: SzText.body,
    bodySmall: SzText.caption,
    labelLarge: SzText.bodyStrong,
    labelMedium: SzText.label,
    labelSmall: SzText.caption,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    fontFamily: SzText.family,
    textTheme: textTheme,
    primaryTextTheme: textTheme,
    scaffoldBackgroundColor: SzColors.background,
    canvasColor: SzColors.background,
    dividerColor: SzColors.border,
    dividerTheme: const DividerThemeData(color: SzColors.border, thickness: 1, space: 1),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    shadowColor: Colors.transparent,
    appBarTheme: const AppBarTheme(
      backgroundColor: SzColors.background,
      foregroundColor: SzColors.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: SzText.title,
    ),
    iconTheme: const IconThemeData(color: SzColors.text, size: SzSize.icon),
    navigationBarTheme: NavigationBarThemeData(
      height: 72,
      backgroundColor: SzColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      indicatorColor: Colors.transparent,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return SzText.label.copyWith(color: selected ? SzColors.accent : SzColors.textSecondary);
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          size: SzSize.icon,
          color: selected ? SzColors.accent : SzColors.textSecondary,
        );
      }),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? SzColors.background : SzColors.textSecondary,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? SzColors.accent : SzColors.border,
      ),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: SzColors.surface,
      contentTextStyle: SzText.body,
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: SzRadius.normalAll,
        side: const BorderSide(color: SzColors.border),
      ),
    ),
  );
}

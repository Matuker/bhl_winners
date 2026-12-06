// Motyw: ciemny albo jasny (wg bieżącej palety, [SzTheme]). Płaskie powierzchnie, bez cieni. Poziom odcieniem,
// ramka tylko przy elementach interaktywnych (pola, przyciski drugorzędne). Główny przycisk kontrastowy do tła.
// Funkcję wywołuje się po ustawieniu jasności ([SzTheme.apply]); kolory tokenów i tak są czytane przy malowaniu.

import 'package:flutter/material.dart';

import 'tokens.dart';

/// Krycie akcentu pod zaznaczonym tekstem w polu: tekst nad nim zostaje czytelny.
const double _selectionAlpha = 0.35;

ThemeData buildSztafetaTheme() {
  final isLight = SzTheme.brightness == Brightness.light;
  final scheme = (isLight ? ColorScheme.light : ColorScheme.dark)(
    primary: SzColors.accent,
    onPrimary: SzColors.background,
    secondary: SzColors.accent,
    onSecondary: SzColors.background,
    surface: SzColors.surface,
    onSurface: SzColors.text,
    onSurfaceVariant: SzColors.textSecondary,
    surfaceContainerHighest: SzColors.surfaceRaised,
    error: SzColors.critical,
    onError: SzColors.background,
    outline: SzColors.borderStrong,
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

  final shape = RoundedRectangleBorder(borderRadius: SzRadius.normalAll);
  const touchSize = Size(SzSize.touch, SzSize.touch);
  const buttonPadding = EdgeInsets.symmetric(horizontal: SzSpace.s16, vertical: SzSpace.s12);

  return ThemeData(
    useMaterial3: true,
    brightness: SzTheme.brightness,
    colorScheme: scheme,
    fontFamily: SzText.family,
    textTheme: textTheme,
    primaryTextTheme: textTheme,
    scaffoldBackgroundColor: SzColors.background,
    canvasColor: SzColors.background,
    dividerColor: SzColors.border,
    dividerTheme: const DividerThemeData(color: SzColors.border, thickness: SzSize.border, space: SzSize.border),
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
    // Powłoka używa SzBottomNav; motyw zostaje na wypadek powrotu do NavigationBar (lista cięć).
    navigationBarTheme: NavigationBarThemeData(
      height: SzSize.navBar,
      backgroundColor: SzColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      indicatorColor: Colors.transparent,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => SzText.labelStrong.copyWith(
          color: states.contains(WidgetState.selected) ? SzColors.text : SzColors.textSecondary,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: SzSize.icon,
          color: states.contains(WidgetState.selected) ? SzColors.text : SzColors.textSecondary,
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: SzColors.primaryButton,
        foregroundColor: SzColors.onPrimaryButton,
        disabledBackgroundColor: SzColors.surface,
        disabledForegroundColor: SzColors.textDim,
        minimumSize: touchSize,
        padding: buttonPadding,
        shape: shape,
        textStyle: SzText.bodyStrong,
        elevation: 0,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: SzColors.primaryButton,
        foregroundColor: SzColors.onPrimaryButton,
        disabledBackgroundColor: SzColors.surface,
        disabledForegroundColor: SzColors.textDim,
        minimumSize: touchSize,
        padding: buttonPadding,
        shape: shape,
        textStyle: SzText.bodyStrong,
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: SzColors.text,
        disabledForegroundColor: SzColors.textDim,
        side: const BorderSide(color: SzColors.borderStrong, width: SzSize.border),
        minimumSize: touchSize,
        padding: buttonPadding,
        shape: shape,
        textStyle: SzText.bodyStrong,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: SzColors.accent,
        disabledForegroundColor: SzColors.textDim,
        minimumSize: touchSize,
        shape: shape,
        textStyle: SzText.bodyStrong,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: SzColors.text, minimumSize: touchSize),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: SzColors.surface,
      contentPadding: const EdgeInsets.all(SzSpace.s16),
      labelStyle: SzText.label,
      floatingLabelStyle: SzText.label.copyWith(color: SzColors.accent),
      hintStyle: SzText.body.copyWith(color: SzColors.textDim),
      helperStyle: SzText.caption,
      counterStyle: SzText.caption,
      errorStyle: SzText.caption.copyWith(color: SzColors.critical),
      prefixIconColor: SzColors.textSecondary,
      suffixIconColor: SzColors.textSecondary,
      border: _fieldBorder(SzColors.borderStrong),
      enabledBorder: _fieldBorder(SzColors.borderStrong),
      disabledBorder: _fieldBorder(SzColors.border),
      focusedBorder: _fieldBorder(SzColors.accent, width: SzSize.borderSelected),
      errorBorder: _fieldBorder(SzColors.critical),
      focusedErrorBorder: _fieldBorder(SzColors.critical, width: SzSize.borderSelected),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: SzColors.accent,
      selectionColor: SzColors.accent.withValues(alpha: _selectionAlpha),
      selectionHandleColor: SzColors.accent,
    ),
    // Stan przełącznika niesie też kształt: znacznik „check” w kółku włączonego.
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? SzColors.background : SzColors.textSecondary,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? SzColors.accent : SzColors.surfaceRaised,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? SzColors.accent : SzColors.borderStrong,
      ),
      thumbIcon: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? const Icon(Icons.check, color: SzColors.accent) : null,
      ),
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: SzColors.textSecondary,
      textColor: SzColors.text,
      titleTextStyle: SzText.body,
      subtitleTextStyle: SzText.caption,
      minTileHeight: SzSize.touch,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: SzColors.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: SzRadius.normalAll,
        side: const BorderSide(color: SzColors.border, width: SzSize.border),
      ),
      titleTextStyle: SzText.title,
      contentTextStyle: SzText.body,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: SzColors.surfaceRaised,
      modalBackgroundColor: SzColors.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
      showDragHandle: true,
      dragHandleColor: SzColors.borderStrong,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(SzRadius.normal)),
        side: const BorderSide(color: SzColors.border, width: SzSize.border),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: SzColors.surfaceRaised,
      contentTextStyle: SzText.bodyStrong,
      actionTextColor: SzColors.accent,
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: SzRadius.normalAll,
        side: const BorderSide(color: SzColors.borderStrong, width: SzSize.border),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: SzColors.accent,
      linearTrackColor: SzColors.border,
      circularTrackColor: SzColors.border,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: SzColors.surfaceRaised,
        borderRadius: SzRadius.smallAll,
        border: Border.all(color: SzColors.borderStrong, width: SzSize.border),
      ),
      textStyle: SzText.label.copyWith(color: SzColors.text),
    ),
  );
}

OutlineInputBorder _fieldBorder(Color color, {double width = SzSize.border}) => OutlineInputBorder(
  borderRadius: SzRadius.normalAll,
  borderSide: BorderSide(color: color, width: width),
);

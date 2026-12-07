import 'package:flutter/material.dart';

import 'tokens.dart';

/// Material theme built from the design tokens. Type scale follows the Figma
/// text styles (display, title/lg|md|sm, body/lg|md|sm, label/lg|md|sm).
ThemeData buildTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? SwColors.dark : SwColors.light;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.accentPrimary,
    onPrimary: c.contentOnAccent,
    primaryContainer: c.accentContainer,
    onPrimaryContainer: c.accentOnContainer,
    secondary: c.accentPrimary,
    onSecondary: c.contentOnAccent,
    secondaryContainer: c.accentContainer,
    onSecondaryContainer: c.accentOnContainer,
    tertiary: c.scanHighlight,
    onTertiary: c.contentOnAccent,
    error: c.statusDanger,
    onError: c.contentOnAccent,
    errorContainer: c.statusDangerContainer,
    onErrorContainer: c.statusDanger,
    surface: c.bgSurface,
    onSurface: c.contentPrimary,
    onSurfaceVariant: c.contentSecondary,
    surfaceContainerLowest: c.bgSurface,
    surfaceContainerLow: c.bgSurfaceAlt,
    surfaceContainer: c.bgSurfaceAlt,
    surfaceContainerHigh: c.bgSunken,
    surfaceContainerHighest: c.bgSunken,
    outline: c.borderDefault,
    outlineVariant: c.borderSubtle,
    inverseSurface: c.bgInverse,
    onInverseSurface: c.contentInverse,
    scrim: c.overlayScrim,
    shadow: const Color(0xFF1C1B19),
  );

  TextStyle t(double size, double height, FontWeight weight, [Color? color]) => TextStyle(
        fontSize: size,
        height: height / size,
        fontWeight: weight,
        color: color ?? c.contentPrimary,
        letterSpacing: 0,
      );
  const regular = FontWeight.w400, medium = FontWeight.w500, bold = FontWeight.w700;
  final text = TextTheme(
    displaySmall: t(28, 36, bold),
    headlineSmall: t(22, 30, bold),
    titleLarge: t(22, 30, bold),
    titleMedium: t(18, 26, medium),
    titleSmall: t(16, 24, medium),
    bodyLarge: t(16, 24, regular),
    bodyMedium: t(14, 22, regular),
    bodySmall: t(12, 18, regular, c.contentSecondary),
    labelLarge: t(16, 24, medium),
    labelMedium: t(14, 20, medium),
    labelSmall: t(12, 16, medium),
  );

  final shapeMd = RoundedRectangleBorder(borderRadius: BorderRadius.circular(SwRadius.md));
  const buttonPadding = EdgeInsets.symmetric(horizontal: SwSpace.s20);

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.bgCanvas,
    canvasColor: c.bgCanvas,
    textTheme: text,
    extensions: [c],
    dividerTheme: DividerThemeData(color: c.borderSubtle, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: c.bgCanvas,
      foregroundColor: c.contentPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleMedium,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: buttonPadding,
        shape: shapeMd,
        textStyle: text.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: buttonPadding,
        shape: shapeMd,
        side: BorderSide(color: c.borderDefault),
        foregroundColor: c.contentPrimary,
        backgroundColor: c.bgSurface,
        textStyle: text.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 40),
        shape: shapeMd,
        foregroundColor: c.contentAccent,
        textStyle: text.labelLarge,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: c.contentPrimary, minimumSize: const Size(40, 40)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.accentPrimary,
      foregroundColor: c.contentOnAccent,
      elevation: 3,
      shape: const CircleBorder(),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.bgSurface,
      selectedColor: c.accentContainer,
      side: BorderSide(color: c.borderDefault),
      shape: const StadiumBorder(),
      labelStyle: text.labelMedium!.copyWith(color: c.contentSecondary),
      secondaryLabelStyle: text.labelMedium!.copyWith(color: c.accentOnContainer),
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: SwSpace.s4),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.bgSunken,
      hintStyle: text.bodyLarge!.copyWith(color: c.contentTertiary),
      contentPadding: const EdgeInsets.symmetric(horizontal: SwSpace.s12, vertical: SwSpace.s12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(SwRadius.md),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(SwRadius.md),
        borderSide: BorderSide(color: c.accentPrimary, width: 2),
      ),
    ),
    cardTheme: CardThemeData(
      color: c.bgSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SwRadius.lg),
        side: BorderSide(color: c.borderSubtle),
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: c.contentSecondary,
      titleTextStyle: text.bodyLarge,
      subtitleTextStyle: text.bodySmall,
      contentPadding: const EdgeInsets.symmetric(horizontal: SwSpace.s16),
      minVerticalPadding: SwSpace.s8,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.bgSurface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: c.accentContainer,
      height: 64,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => text.labelSmall!.copyWith(
          color: states.contains(WidgetState.selected) ? c.contentAccent : c.contentTertiary,
        ),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.bgSurface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(SwRadius.xl)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.bgSurface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(SwRadius.lg)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.bgInverse,
      contentTextStyle: text.bodyMedium!.copyWith(color: c.contentInverse),
      behavior: SnackBarBehavior.floating,
      shape: shapeMd,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? c.accentPrimary : c.borderDefault,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accentPrimary),
  );
}

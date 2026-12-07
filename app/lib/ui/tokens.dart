import 'package:flutter/material.dart';

/// Colour roles of the design system. Mirrors the Figma variable collection
/// "Color" (modes Light / Dark); names map 1:1 (`bg/surface-alt` -> `bgSurfaceAlt`).
@immutable
class SwColors extends ThemeExtension<SwColors> {
  const SwColors({
    required this.bgCanvas,
    required this.bgSurface,
    required this.bgSurfaceAlt,
    required this.bgSunken,
    required this.bgInverse,
    required this.contentPrimary,
    required this.contentSecondary,
    required this.contentTertiary,
    required this.contentInverse,
    required this.contentOnAccent,
    required this.contentAccent,
    required this.borderSubtle,
    required this.borderDefault,
    required this.accentPrimary,
    required this.accentPrimaryPressed,
    required this.accentContainer,
    required this.accentOnContainer,
    required this.scanHighlight,
    required this.statusSuccess,
    required this.statusWarning,
    required this.statusWarningContainer,
    required this.statusDanger,
    required this.statusDangerContainer,
    required this.overlayScrim,
  });

  final Color bgCanvas;
  final Color bgSurface;
  final Color bgSurfaceAlt;
  final Color bgSunken;
  final Color bgInverse;
  final Color contentPrimary;
  final Color contentSecondary;
  final Color contentTertiary;
  final Color contentInverse;
  final Color contentOnAccent;
  final Color contentAccent;
  final Color borderSubtle;
  final Color borderDefault;
  final Color accentPrimary;
  final Color accentPrimaryPressed;
  final Color accentContainer;
  final Color accentOnContainer;

  /// Detected page outline and capture feedback on the camera preview.
  final Color scanHighlight;
  final Color statusSuccess;
  final Color statusWarning;
  final Color statusWarningContainer;
  final Color statusDanger;
  final Color statusDangerContainer;
  final Color overlayScrim;

  static const light = SwColors(
    bgCanvas: Color(0xFFF4F2ED),
    bgSurface: Color(0xFFFFFFFF),
    bgSurfaceAlt: Color(0xFFFAF9F6),
    bgSunken: Color(0xFFE9E6DF),
    bgInverse: Color(0xFF1C1B19),
    contentPrimary: Color(0xFF1C1B19),
    contentSecondary: Color(0xFF6B675F),
    contentTertiary: Color(0xFF8E897F),
    contentInverse: Color(0xFFFFFFFF),
    contentOnAccent: Color(0xFFFFFFFF),
    contentAccent: Color(0xFF2F54C8),
    borderSubtle: Color(0xFFE9E6DF),
    borderDefault: Color(0xFFD9D5CC),
    accentPrimary: Color(0xFF2F54C8),
    accentPrimaryPressed: Color(0xFF2443A3),
    accentContainer: Color(0xFFEEF2FF),
    accentOnContainer: Color(0xFF2443A3),
    scanHighlight: Color(0xFF12B894),
    statusSuccess: Color(0xFF0B9478),
    statusWarning: Color(0xFFB97A12),
    statusWarningContainer: Color(0xFFFBEFD5),
    statusDanger: Color(0xFFB5352F),
    statusDangerContainer: Color(0xFFFBE3E1),
    overlayScrim: Color(0x73000000),
  );

  static const dark = SwColors(
    bgCanvas: Color(0xFF0F1114),
    bgSurface: Color(0xFF1B1E23),
    bgSurfaceAlt: Color(0xFF23272E),
    bgSunken: Color(0xFF30353E),
    bgInverse: Color(0xFFE4E6EA),
    contentPrimary: Color(0xFFF1F2F4),
    contentSecondary: Color(0xFFA9AFBA),
    contentTertiary: Color(0xFF8A919E),
    contentInverse: Color(0xFF0F1114),
    contentOnAccent: Color(0xFFFFFFFF),
    contentAccent: Color(0xFF9DB2FF),
    borderSubtle: Color(0xFF30353E),
    borderDefault: Color(0xFF444B57),
    accentPrimary: Color(0xFF4A6AE8),
    accentPrimaryPressed: Color(0xFF7390F7),
    accentContainer: Color(0xFF16244F),
    accentOnContainer: Color(0xFFDDE5FF),
    scanHighlight: Color(0xFF2DD4B0),
    statusSuccess: Color(0xFF2DD4B0),
    statusWarning: Color(0xFFD9941F),
    statusWarningContainer: Color(0xFF3A2C10),
    statusDanger: Color(0xFFD2453F),
    statusDangerContainer: Color(0xFF3F1917),
    overlayScrim: Color(0x73000000),
  );

  @override
  SwColors copyWith() => this;

  @override
  SwColors lerp(SwColors? other, double t) {
    if (other == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return SwColors(
      bgCanvas: c(bgCanvas, other.bgCanvas),
      bgSurface: c(bgSurface, other.bgSurface),
      bgSurfaceAlt: c(bgSurfaceAlt, other.bgSurfaceAlt),
      bgSunken: c(bgSunken, other.bgSunken),
      bgInverse: c(bgInverse, other.bgInverse),
      contentPrimary: c(contentPrimary, other.contentPrimary),
      contentSecondary: c(contentSecondary, other.contentSecondary),
      contentTertiary: c(contentTertiary, other.contentTertiary),
      contentInverse: c(contentInverse, other.contentInverse),
      contentOnAccent: c(contentOnAccent, other.contentOnAccent),
      contentAccent: c(contentAccent, other.contentAccent),
      borderSubtle: c(borderSubtle, other.borderSubtle),
      borderDefault: c(borderDefault, other.borderDefault),
      accentPrimary: c(accentPrimary, other.accentPrimary),
      accentPrimaryPressed: c(accentPrimaryPressed, other.accentPrimaryPressed),
      accentContainer: c(accentContainer, other.accentContainer),
      accentOnContainer: c(accentOnContainer, other.accentOnContainer),
      scanHighlight: c(scanHighlight, other.scanHighlight),
      statusSuccess: c(statusSuccess, other.statusSuccess),
      statusWarning: c(statusWarning, other.statusWarning),
      statusWarningContainer: c(statusWarningContainer, other.statusWarningContainer),
      statusDanger: c(statusDanger, other.statusDanger),
      statusDangerContainer: c(statusDangerContainer, other.statusDangerContainer),
      overlayScrim: c(overlayScrim, other.overlayScrim),
    );
  }
}

/// Spacing scale (Figma `space/*`), in logical pixels.
abstract final class SwSpace {
  static const double s2 = 2;
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s20 = 20;
  static const double s24 = 24;
  static const double s32 = 32;
  static const double s40 = 40;
  static const double s48 = 48;
}

/// Corner radii (Figma `radius/*`).
abstract final class SwRadius {
  static const double sm = 6;
  static const double md = 10;
  static const double lg = 16;
  static const double xl = 24;
  static const double full = 999;
}

/// Window width classes: phone layout below [medium], sidebar layout from
/// [medium], three-pane editor from [expanded].
abstract final class SwBreakpoints {
  static const double medium = 600;
  static const double expanded = 1024;
}

extension SwThemeContext on BuildContext {
  SwColors get sw => Theme.of(this).extension<SwColors>()!;
}

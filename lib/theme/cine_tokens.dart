import 'package:material_ui/material_ui.dart';

/// Tier 1 raw colour primitives. Do not reference directly inside widgets;
/// use [CineColors] semantic tokens instead.
abstract final class CinePrimitives {
  static const Color neutral950 = Color(0xFF0D0D0E);
  static const Color neutral900 = Color(0xFF1E1E20);
  static const Color neutral850 = Color(0xFF262629);
  static const Color neutral800 = Color(0xFF2A2A2D);
  static const Color neutral750 = Color(0xFF343438);
  static const Color neutral700 = Color(0xFF38383C);
  static const Color neutral400 = Color(0xFF6E6E73);
  static const Color neutral300 = Color(0xFF9A9AA0);
  static const Color neutral50 = Color(0xFFF5F5F7);
  static const Color pureWhite = Color(0xFFFFFFFF);
  static const Color pureBlack = Color(0xFF000000);

  // Optical Kelvin spectrum stops (2,000K -> 7,000K)
  static const Color kelvin2000 = Color(0xFFFF6B1A);
  static const Color kelvin3500 = Color(0xFFFFA74F);
  static const Color kelvin5200 = Color(0xFFFFFFFF);
  static const Color kelvin6200 = Color(0xFF8EC5FF);
  static const Color kelvin7000 = Color(0xFF2D7FF9);

  // Optical Tint spectrum stops (Green +5 -> 0 -> Magenta -5)
  static const Color tintGreen = Color(0xFF8FF0A4);
  static const Color tintNeutral = Color(0xFFFFFFFF);
  static const Color tintMagenta = Color(0xFFE88CE8);

  // Status tokens
  static const Color statusAlert = Color(0xFFFF453A);
  static const Color statusMatch = Color(0xFF30D158);
  static const Color statusWarn = Color(0xFFFFD60A);
}

/// Tier 2 semantic colour tokens consumed by components and screens.
abstract final class CineColors {
  static const Color canvas = CinePrimitives.neutral950;
  static Color get instrumentSurface =>
      CinePrimitives.neutral900.withValues(alpha: 0.94);
  static const Color sheetSurface = CinePrimitives.neutral850;
  static const Color traySurface = CinePrimitives.neutral800;
  static const Color activeSurface = CinePrimitives.neutral750;
  static const Color hairline = CinePrimitives.neutral700;

  static const Color textPrimary = CinePrimitives.neutral50;
  static const Color textSecondary = CinePrimitives.neutral300;
  static const Color textMuted = CinePrimitives.neutral400;

  static const Color shutterFill = CinePrimitives.pureWhite;
  static const Color shutterInnerRing = CinePrimitives.neutral900;
  static const Color thumbFill = CinePrimitives.pureWhite;
  static const Color thumbBorder = CinePrimitives.neutral950;

  static const Color holdAccent = CinePrimitives.statusAlert;
  static const Color matchAccent = CinePrimitives.statusMatch;
  static const Color warnAccent = CinePrimitives.statusWarn;
  static const Color overlayScrim = CinePrimitives.pureBlack;

  static const List<Color> kelvinGradient = <Color>[
    CinePrimitives.kelvin2000,
    CinePrimitives.kelvin3500,
    CinePrimitives.kelvin5200,
    CinePrimitives.kelvin6200,
    CinePrimitives.kelvin7000,
  ];

  static const List<double> kelvinStops = <double>[
    0.0,
    0.28,
    0.60,
    0.82,
    1.0,
  ];

  static const List<Color> tintGradient = <Color>[
    CinePrimitives.tintGreen,
    CinePrimitives.tintNeutral,
    CinePrimitives.tintMagenta,
  ];

  static const List<double> tintStops = <double>[0.0, 0.5, 1.0];
}

/// Tier 3 component geometry tokens.
abstract final class CineRadii {
  static const double instrumentCard = 20.0;
  static const double sheet = 24.0;
  static const double chip = 10.0;
  static const double pill = 999.0;
}

abstract final class CineSpacing {
  static const double xs = 4.0;
  static const double sm = 8.0;
  static const double md = 12.0;
  static const double lg = 16.0;
  static const double xl = 20.0;
  static const double minTapTarget = 44.0;
}

abstract final class CineMotion {
  static const Duration press = Duration(milliseconds: 120);
  static const Duration tray = Duration(milliseconds: 180);
  static const Duration sheet = Duration(milliseconds: 260);
  static const Curve easeOut = Curves.easeOutCubic;

  static Duration resolve(BuildContext context, Duration duration) {
    return MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
  }
}

/// Typography tokens with mandatory tabular figures on all numeric values.
abstract final class CineTypography {
  static const List<FontFeature> tabular = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  static const TextStyle heroKelvin = TextStyle(
    fontSize: 52,
    fontWeight: FontWeight.w600,
    letterSpacing: -1.5,
    height: 1.02,
    color: CineColors.textPrimary,
    fontFeatures: tabular,
  );

  static const TextStyle heroTint = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.2,
    height: 1.1,
    color: CineColors.textPrimary,
    fontFeatures: tabular,
  );

  static const TextStyle ndReadout = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    color: CineColors.textPrimary,
    fontFeatures: tabular,
  );

  static const TextStyle paramLabel = TextStyle(
    fontSize: 10,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.6,
    height: 1.1,
    color: CineColors.textSecondary,
  );

  static const TextStyle paramValue = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.1,
    height: 1.2,
    color: CineColors.textPrimary,
    fontFeatures: tabular,
  );

  static const TextStyle spectrumTick = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.1,
    color: CineColors.textSecondary,
    fontFeatures: tabular,
  );

  static const TextStyle zoomReadout = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w600,
    color: CineColors.textPrimary,
    fontFeatures: tabular,
  );

  static const TextStyle body = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.4,
    color: CineColors.textPrimary,
  );

  static const TextStyle caption = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.3,
    color: CineColors.textSecondary,
    fontFeatures: tabular,
  );

  static const TextStyle sheetTitle = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.3,
    color: CineColors.textPrimary,
  );
}

import 'package:material_ui/material_ui.dart';
import 'package:open_cine_meter/theme/cine_tokens.dart';

ThemeData buildCineTheme() {
  return ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    scaffoldBackgroundColor: CineColors.canvas,
    colorScheme: const ColorScheme.dark(
      surface: CineColors.sheetSurface,
      primary: CineColors.textPrimary,
      onPrimary: CineColors.canvas,
      secondary: CineColors.textSecondary,
      error: CineColors.holdAccent,
    ),
    dividerColor: CineColors.hairline,
    sliderTheme: SliderThemeData(
      activeTrackColor: CineColors.textPrimary,
      inactiveTrackColor: CineColors.hairline,
      thumbColor: CineColors.thumbFill,
      overlayColor: CineColors.textPrimary.withValues(alpha: 0.14),
      trackHeight: 4,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        return states.contains(WidgetState.selected)
            ? CineColors.canvas
            : CineColors.textSecondary;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        return states.contains(WidgetState.selected)
            ? CineColors.textPrimary
            : CineColors.traySurface;
      }),
    ),
  );
}

import 'package:material_ui/material_ui.dart';
import 'retain_theme_tokens.dart';

ThemeData buildTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final tokens = isDark ? RetainThemeTokens.dark : RetainThemeTokens.light;

  final primary = isDark ? const Color(0xFF60A5FA) : const Color(0xFF1D4ED8);
  final surface = isDark ? const Color(0xFF0B1120) : const Color(0xFFF1F5F9);
  final cardBg = isDark ? const Color(0xFF111827) : const Color(0xFFFFFFFF);
  final textColor = isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);

  final colorScheme = ColorScheme(
    brightness: brightness,
    primary: primary,
    onPrimary: isDark ? const Color(0xFF0B1120) : const Color(0xFFFFFFFF),
    secondary: isDark ? const Color(0xFF818CF8) : const Color(0xFF4338CA),
    onSecondary: isDark ? const Color(0xFFFFFFFF) : const Color(0xFFFFFFFF),
    error: tokens.error,
    onError: const Color(0xFFFFFFFF),
    surface: surface,
    onSurface: textColor,
    surfaceContainerLowest: surface,
    surfaceContainerLow: cardBg,
    surfaceContainer: cardBg,
    surfaceContainerHigh: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
    surfaceContainerHighest: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
    onSurfaceVariant: tokens.metadataSlate,
    outline: tokens.cardBorder,
    outlineVariant: tokens.cardBorder,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: surface,
    appBarTheme: AppBarTheme(
      backgroundColor: surface,
      foregroundColor: textColor,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    textTheme: ThemeData(brightness: brightness).textTheme.apply(
      bodyColor: textColor,
      displayColor: textColor,
    ),
    cardTheme: CardThemeData(
      color: cardBg,
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: tokens.cardBorder),
        borderRadius: BorderRadius.circular(16),
      ),
    ),
    extensions: <ThemeExtension<dynamic>>[tokens],
  );
}
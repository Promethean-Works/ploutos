import 'package:material_ui/material_ui.dart';

/// "Ploutos Gold" palette: dark slate with warm gold.
abstract final class PloutosColors {
  static const canvas = Color(0xFF12161F);
  static const surface = Color(0xFF1A202B);
  static const surfaceHigh = Color(0xFF232B38);
  static const border = Color(0xFF2E3746);
  static const gold = Color(0xFFD4AF37);
  static const goldSoft = Color(0xFFE8CF7A);
  static const ink = Color(0xFFF1EEE6);
  static const mutedInk = Color(0xFF9AA3B2);
  static const inflow = Color(0xFF6FCF97);
  static const outflow = Color(0xFFEB6F5F);

  static const chart = <Color>[
    gold,
    Color(0xFFB9824A),
    Color(0xFF6E8FB5),
    Color(0xFF8BBF9F),
    Color(0xFFC0675B),
    Color(0xFF9C7BC4),
    Color(0xFF7A8494),
  ];
}

abstract final class PloutosTheme {
  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(seedColor: PloutosColors.gold, brightness: Brightness.dark).copyWith(
      primary: PloutosColors.gold,
      onPrimary: PloutosColors.canvas,
      secondary: PloutosColors.goldSoft,
      onSecondary: PloutosColors.canvas,
      secondaryContainer: const Color(0xFF3A3220),
      onSecondaryContainer: PloutosColors.goldSoft,
      error: PloutosColors.outflow,
      surface: PloutosColors.canvas,
      onSurface: PloutosColors.ink,
      onSurfaceVariant: PloutosColors.mutedInk,
      surfaceContainerLowest: PloutosColors.canvas,
      surfaceContainerLow: PloutosColors.surface,
      surfaceContainer: PloutosColors.surface,
      surfaceContainerHigh: PloutosColors.surfaceHigh,
      surfaceContainerHighest: PloutosColors.surfaceHigh,
      outline: PloutosColors.mutedInk,
      outlineVariant: PloutosColors.border,
    );

    final base = ThemeData(brightness: Brightness.dark).textTheme;
    final textTheme = base
        .copyWith(
          displaySmall: base.displaySmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.5),
          headlineMedium: base.headlineMedium?.copyWith(fontFamily: 'LibreBaskerville'),
          headlineSmall: base.headlineSmall?.copyWith(fontFamily: 'LibreBaskerville'),
          titleLarge: base.titleLarge?.copyWith(fontFamily: 'LibreBaskerville'),
        )
        .apply(bodyColor: PloutosColors.ink, displayColor: PloutosColors.ink);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      textTheme: textTheme,
      scaffoldBackgroundColor: PloutosColors.canvas,
      appBarTheme: AppBarTheme(
        backgroundColor: PloutosColors.canvas,
        foregroundColor: PloutosColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge?.copyWith(color: PloutosColors.gold),
      ),
      cardTheme: CardThemeData(
        color: PloutosColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: PloutosColors.border),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: PloutosColors.surface,
        indicatorColor: scheme.secondaryContainer,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(color: s.contains(WidgetState.selected) ? PloutosColors.gold : PloutosColors.mutedInk),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => TextStyle(
            fontSize: 12,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: s.contains(WidgetState.selected) ? PloutosColors.gold : PloutosColors.mutedInk,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: PloutosColors.gold,
          foregroundColor: PloutosColors.canvas,
          minimumSize: const Size(0, 52),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: PloutosColors.gold,
          side: const BorderSide(color: PloutosColors.gold, width: 1.2),
          shape: const StadiumBorder(),
          minimumSize: const Size(0, 44),
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: PloutosColors.gold,
        foregroundColor: PloutosColors.canvas,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: PloutosColors.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: PloutosColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: PloutosColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: PloutosColors.gold, width: 1.5),
        ),
      ),
      dividerTheme: const DividerThemeData(color: PloutosColors.border, space: 1),
      bottomSheetTheme: const BottomSheetThemeData(backgroundColor: PloutosColors.surface, showDragHandle: true),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'page_transitions.dart';
import 'ui_motion.dart';

abstract final class DoubanColors {
  static const Color green = Color(0xFF00B51D);
  static const Color greenDark = Color(0xFF008F17);
  static const Color starGold = Color(0xFFFFAC2D);
  static const Color rankGold = Color(0xFFE6A23C);
  static const Color rankSilver = Color(0xFF909399);
  static const Color rankBronze = Color(0xFFC97A4A);

  static const Color lightBg = Color(0xFFF7F8FA);
  static const Color lightCard = Color(0xFFFFFFFF);
  static const Color lightSubtle = Color(0xFFF0F2F5);
  static const Color lightText = Color(0xFF191919);
  static const Color lightTextSecondary = Color(0xFF666666);
  static const Color lightTextMuted = Color(0xFF999999);
  static const Color lightDivider = Color(0xFFEEEEEE);

  static const Color darkBg = Color(0xFF121315);
  static const Color darkCard = Color(0xFF1C1E22);
  static const Color darkSubtle = Color(0xFF26292E);
  static const Color darkText = Color(0xFFF0F2F5);
  static const Color darkTextSecondary = Color(0xFFAEB4BC);
  static const Color darkTextMuted = Color(0xFF7B828C);
  static const Color darkDivider = Color(0xFF2A2D33);
}

Color? parseHexColor(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  var hex = raw.trim().replaceFirst('#', '');
  if (hex.length == 6) hex = 'FF$hex';
  if (hex.length != 8) return null;
  final value = int.tryParse(hex, radix: 16);
  if (value == null) return null;
  return Color(value);
}

String formatCount(int count) {
  if (count >= 10000) {
    final w = count / 10000.0;
    return w >= 10 ? '${w.toStringAsFixed(0)}万' : '${w.toStringAsFixed(1)}万';
  }
  return count.toString();
}

abstract final class DoubanTheme {
  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: DoubanColors.green,
      brightness: Brightness.light,
      primary: DoubanColors.green,
      surface: DoubanColors.lightCard,
    ).copyWith(
      surfaceContainerLowest: DoubanColors.lightCard,
      surfaceContainerLow: const Color(0xFFFAFBFD),
      surfaceContainer: DoubanColors.lightSubtle,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: DoubanColors.lightBg,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: ParallaxDepthPageTransitionsBuilder(),
          TargetPlatform.iOS: ParallaxDepthPageTransitionsBuilder(),
        },
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: DoubanColors.lightCard,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        showDragHandle: true,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: DoubanColors.lightBg,
        foregroundColor: DoubanColors.lightText,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: DoubanColors.lightCard,
        surfaceTintColor: Colors.transparent,
        indicatorColor: DoubanColors.green.withValues(alpha: 0.14),
        height: 64,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? DoubanColors.green : DoubanColors.lightTextSecondary,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 23,
            color: selected ? DoubanColors.green : DoubanColors.lightTextSecondary,
          );
        }),
      ),
      dividerColor: DoubanColors.lightDivider,
      cardTheme: CardThemeData(
        color: DoubanColors.lightCard,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: DoubanColors.green,
      brightness: Brightness.dark,
      primary: DoubanColors.green,
      surface: DoubanColors.darkCard,
    ).copyWith(
      surfaceContainerLowest: const Color(0xFF16181B),
      surfaceContainerLow: DoubanColors.darkCard,
      surfaceContainer: DoubanColors.darkSubtle,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: DoubanColors.darkBg,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: ParallaxDepthPageTransitionsBuilder(),
          TargetPlatform.iOS: ParallaxDepthPageTransitionsBuilder(),
        },
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: DoubanColors.darkCard,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        showDragHandle: true,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: DoubanColors.darkBg,
        foregroundColor: DoubanColors.darkText,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: DoubanColors.darkCard,
        surfaceTintColor: Colors.transparent,
        indicatorColor: DoubanColors.green.withValues(alpha: 0.2),
        height: 64,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? DoubanColors.green : DoubanColors.darkTextSecondary,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 23,
            color: selected ? DoubanColors.green : DoubanColors.darkTextSecondary,
          );
        }),
      ),
      dividerColor: DoubanColors.darkDivider,
      cardTheme: CardThemeData(
        color: DoubanColors.darkCard,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  static AnimationStyle get sheetAnimation => AppMotion.sheetAnimationStyle;
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class FitCoachColors {
  static const background = Color(0xFF070F2B);
  static const surface = Color(0xFF14234B);
  static const surfaceHover = Color(0xFF1E3262);
  static const input = Color(0xFF0C1838);
  static const border = Color(0xFF2D4275);
  static const blue = Color(0xFF5684FF);
  static const cyan = Color(0xFF59D5FF);
  static const purple = Color(0xFFA17AFF);
  static const success = Color(0xFF52D9B0);
  // Compatibility names for existing screen accents.
  static const green = blue;
  static const lime = cyan;
  static const warning = Color(0xFFFFD181);
  static const danger = Color(0xFFFF859E);
  static const textPrimary = Color(0xFFF6F8FF);
  static const textSecondary = Color(0xFFC5CEEB);
  static const textMuted = Color(0xFF9BAACF);
  static const primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF50BCFF), Color(0xFF5261FF), Color(0xFF762FFF)],
    stops: [0, 0.45, 1],
  );
  static const cardGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1B3064), Color(0xFF101D43)],
  );
}

class FitCoachTheme {
  static ThemeData get dark {
    final base = ThemeData(
        useMaterial3: true, brightness: Brightness.dark, fontFamily: 'Roboto');
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
    return base.copyWith(
      scaffoldBackgroundColor: FitCoachColors.background,
      colorScheme: const ColorScheme.dark(
        primary: FitCoachColors.blue,
        onPrimary: Colors.white,
        secondary: FitCoachColors.purple,
        onSecondary: Colors.white,
        tertiary: FitCoachColors.cyan,
        surface: FitCoachColors.surface,
        onSurface: FitCoachColors.textPrimary,
        error: FitCoachColors.danger,
        outline: FitCoachColors.border,
      ),
      textTheme: base.textTheme
          .apply(
            bodyColor: FitCoachColors.textPrimary,
            displayColor: FitCoachColors.textPrimary,
          )
          .copyWith(
            headlineMedium: const TextStyle(
              fontFamily: 'Roboto',
              fontSize: 28,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.8,
            ),
            headlineSmall: const TextStyle(
              fontFamily: 'Roboto',
              fontSize: 24,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
            ),
            titleLarge: const TextStyle(
              fontFamily: 'Roboto',
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
            titleMedium: const TextStyle(
              fontFamily: 'Roboto',
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
            bodyMedium: const TextStyle(
              fontFamily: 'Roboto',
              fontSize: 14,
              height: 1.45,
              color: FitCoachColors.textSecondary,
            ),
            bodySmall: const TextStyle(
              fontFamily: 'Roboto',
              fontSize: 12,
              height: 1.4,
              color: FitCoachColors.textMuted,
            ),
          ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: FitCoachColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        titleTextStyle: TextStyle(
            fontFamily: 'Roboto', fontSize: 19, fontWeight: FontWeight.w700),
      ),
      cardTheme: CardThemeData(
        color: FitCoachColors.surface,
        margin: EdgeInsets.zero,
        shape: shape,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: FitCoachColors.input,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 18,
        ),
        labelStyle: const TextStyle(
            fontFamily: 'Roboto', color: FitCoachColors.textSecondary),
        hintStyle: const TextStyle(
            fontFamily: 'Roboto', color: FitCoachColors.textMuted),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: FitCoachColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: FitCoachColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: FitCoachColors.blue, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: FitCoachColors.blue,
          foregroundColor: Colors.white,
          minimumSize: const Size(48, 52),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: const TextStyle(
              fontFamily: 'Roboto', fontSize: 15, fontWeight: FontWeight.w700),
          shape: shape,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: FitCoachColors.blue,
          foregroundColor: Colors.white,
          minimumSize: const Size(48, 52),
          shape: shape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: FitCoachColors.textPrimary,
          minimumSize: const Size(48, 52),
          side: const BorderSide(color: FitCoachColors.border),
          shape: shape,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: FitCoachColors.cyan),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: FitCoachColors.input,
        selectedColor: FitCoachColors.blue.withValues(alpha: 0.25),
        side: const BorderSide(color: FitCoachColors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        labelStyle: const TextStyle(
          fontFamily: 'Roboto',
          color: FitCoachColors.textSecondary,
          fontSize: 12,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: FitCoachColors.textPrimary,
        unselectedLabelColor: FitCoachColors.textMuted,
        indicatorColor: FitCoachColors.purple,
        dividerColor: FitCoachColors.border,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        indicatorColor: FitCoachColors.blue.withValues(alpha: 0.24),
        height: 72,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: 'Roboto',
            color: states.contains(WidgetState.selected)
                ? Colors.white
                : FitCoachColors.textMuted,
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? Colors.white
                : FitCoachColors.textMuted,
            size: 23,
          ),
        ),
      ),
      dividerColor: FitCoachColors.border,
      snackBarTheme: SnackBarThemeData(
        backgroundColor: FitCoachColors.surfaceHover,
        behavior: SnackBarBehavior.floating,
        contentTextStyle:
            const TextStyle(fontFamily: 'Roboto', color: Colors.white),
        shape: shape,
      ),
    );
  }
}

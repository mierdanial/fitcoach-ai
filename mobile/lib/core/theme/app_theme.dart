import 'package:flutter/material.dart';

class FitCoachColors {
  static const background = Color(0xFF1A2332);
  static const surface = Color(0xFF243447);
  static const surfaceHover = Color(0xFF2D3F57);
  static const input = Color(0xFF1E2D40);

  static const border = Color(0xFF3A5070);

  static const green = Color(0xFF00FF9D);
  static const purple = Color(0xFFC084FC);
  static const lime = Color(0xFFCCFF44);

  static const warning = Color(0xFFFCD34D);
  static const danger = Color(0xFFFB7185);

  static const textPrimary = Color(0xFFFFFFFF);
  static const textSecondary = Color(0xFFC8DCEA);
  static const textMuted = Color(0xFF94B8D4);
}

class FitCoachTheme {
  static ThemeData get dark {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,

      scaffoldBackgroundColor: FitCoachColors.background,

      colorScheme: const ColorScheme.dark(
        primary: FitCoachColors.green,
        secondary: FitCoachColors.purple,
        tertiary: FitCoachColors.lime,
        surface: FitCoachColors.surface,
        error: FitCoachColors.danger,
      ),

      cardTheme: const CardThemeData(
        color: FitCoachColors.surface,
        margin: EdgeInsets.zero,
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: FitCoachColors.input,

        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(
            color: FitCoachColors.border,
          ),
        ),

        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(
            color: FitCoachColors.border,
          ),
        ),

        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(
            color: FitCoachColors.green,
          ),
        ),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: FitCoachColors.green,
          foregroundColor: Colors.black,
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),

      dividerColor: FitCoachColors.border,
    );
  }
}
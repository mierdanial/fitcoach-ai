import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class FitCoachColors {
  // Brand artwork stays independent of the quieter interface palette.
  static const logoOrange = Color(0xFFFF5A36);
  static const logoInk = Color(0xFF0F100D);
  static const primary = Color(0xFF8DAEDB);
  static const onPrimary = Color(0xFF111A27);
  static const accent = Color(0xFFA1BCE1);
  static const highlight = Color(0xFFB9CBE2);
  static const teal = Color(0xFF8EBEB4);
  static const silver = Color(0xFFB1BAC8);
  static const background = Color(0xFF111419);
  static const surface = Color(0xFF1A2029);
  static const surfaceHover = Color(0xFF252E3A);
  static const input = Color(0xFF141920);
  static const border = Color(0xFF394453);
  static const primaryContainer = Color(0xFF283B54);
  static const success = Color(0xFF95C6AE);
  static const warning = Color(0xFFDCC28D);
  static const danger = Color(0xFFE6A0A6);
  static const textPrimary = Color(0xFFEDF1F7);
  static const textSecondary = Color(0xFFC1CAD6);
  static const textMuted = Color(0xFF96A3B4);
  static const backgroundGradient = RadialGradient(
    center: Alignment(-0.9, -1.1),
    radius: 1.5,
    colors: [Color(0xFF1B222C), Color(0xFF141A22), background],
    stops: [0, 0.38, 1],
  );
  static const primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFA6BFDF), primary],
  );
  static const cardGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF202733), Color(0xFF191F28)],
  );
  static const messageGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [primaryContainer, Color(0xFF243141)],
  );
}

class FitCoachTheme {
  static const systemUiOverlay = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: FitCoachColors.background,
    systemNavigationBarIconBrightness: Brightness.light,
  );

  static ThemeData get dark {
    final scheme = ColorScheme.fromSeed(
      seedColor: FitCoachColors.primary,
      brightness: Brightness.dark,
    ).copyWith(
      primary: FitCoachColors.primary,
      onPrimary: FitCoachColors.onPrimary,
      primaryContainer: FitCoachColors.primaryContainer,
      onPrimaryContainer: FitCoachColors.highlight,
      secondary: FitCoachColors.silver,
      onSecondary: FitCoachColors.onPrimary,
      secondaryContainer: FitCoachColors.primaryContainer,
      onSecondaryContainer: FitCoachColors.highlight,
      tertiary: FitCoachColors.teal,
      onTertiary: FitCoachColors.onPrimary,
      surface: FitCoachColors.surface,
      surfaceDim: FitCoachColors.background,
      surfaceBright: FitCoachColors.surfaceHover,
      surfaceContainerLowest: FitCoachColors.background,
      surfaceContainerLow: FitCoachColors.input,
      surfaceContainer: FitCoachColors.surface,
      surfaceContainerHigh: FitCoachColors.surface,
      surfaceContainerHighest: FitCoachColors.surfaceHover,
      onSurface: FitCoachColors.textPrimary,
      onSurfaceVariant: FitCoachColors.textSecondary,
      surfaceTint: Colors.transparent,
      error: FitCoachColors.danger,
      onError: FitCoachColors.onPrimary,
      outline: FitCoachColors.border,
      outlineVariant: FitCoachColors.border,
      inverseSurface: FitCoachColors.textPrimary,
      onInverseSurface: FitCoachColors.onPrimary,
    );
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: 'Roboto',
      colorScheme: scheme,
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
    return base.copyWith(
      scaffoldBackgroundColor: FitCoachColors.background,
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
        systemOverlayStyle: systemUiOverlay,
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
          borderSide:
              const BorderSide(color: FitCoachColors.accent, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: FitCoachColors.primary,
          foregroundColor: FitCoachColors.onPrimary,
          minimumSize: const Size(48, 52),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: const TextStyle(
              fontFamily: 'Roboto', fontSize: 15, fontWeight: FontWeight.w700),
          shape: shape,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: FitCoachColors.primary,
          foregroundColor: FitCoachColors.onPrimary,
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
        style: TextButton.styleFrom(foregroundColor: FitCoachColors.accent),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: FitCoachColors.input,
        selectedColor: FitCoachColors.primaryContainer,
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
        indicatorColor: FitCoachColors.accent,
        dividerColor: FitCoachColors.border,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        indicatorColor: FitCoachColors.primaryContainer,
        height: 72,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: 'Roboto',
            color: states.contains(WidgetState.selected)
                ? FitCoachColors.accent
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
                ? FitCoachColors.accent
                : FitCoachColors.textMuted,
            size: 23,
          ),
        ),
      ),
      navigationDrawerTheme: const NavigationDrawerThemeData(
        backgroundColor: FitCoachColors.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: FitCoachColors.primaryContainer,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: FitCoachColors.surface,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: FitCoachColors.textMuted,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: FitCoachColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: shape,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: FitCoachColors.accent,
        selectionColor: FitCoachColors.primary.withValues(alpha: 0.3),
        selectionHandleColor: FitCoachColors.accent,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: FitCoachColors.accent,
        linearTrackColor: FitCoachColors.border,
      ),
      dividerColor: FitCoachColors.border,
      snackBarTheme: SnackBarThemeData(
        backgroundColor: FitCoachColors.surfaceHover,
        behavior: SnackBarBehavior.floating,
        contentTextStyle: const TextStyle(
            fontFamily: 'Roboto', color: FitCoachColors.textPrimary),
        shape: shape,
      ),
    );
  }
}

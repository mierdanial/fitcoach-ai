import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Colour tokens for the whole app. One light design system for every role.
///
/// Older token names (accent, highlight, surfaceHover, …) are kept and mapped
/// onto the new palette so every screen picks the redesign up from here.
class FitCoachColors {
  // Brand artwork (logo tile). The interface primary below is the same coral.
  static const logoOrange = Color(0xFFFF5A36);
  static const logoInk = Color(0xFF0F100D);

  // Core palette.
  static const background = Color(0xFFF8FAFC);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceMuted = Color(0xFFF1F5F9);
  static const sidebar = Color(0xFF172033);
  static const sidebarRaised = Color(0xFF223049);
  static const sidebarBorder = Color(0xFF2A3650);
  static const sidebarText = Color(0xFFE2E8F0);
  static const sidebarMuted = Color(0xFF94A3B8);
  static const primary = Color(0xFFFE5A35); // CoachRing coral
  static const primaryHover = Color(0xFFE54A27); // pressed
  static const primaryTint = Color(0xFFFFF1EC);
  static const onPrimary = Color(0xFFFFFFFF);
  static const primaryText = Color(0xFFB83214); // coral text on the coral tint
  static const secondary = Color(0xFF0D9488);
  static const secondaryTint = Color(0xFFF0FDFA);
  static const textPrimary = Color(0xFF0F172A);
  static const textSecondary = Color(0xFF475569);
  static const textMuted = Color(0xFF64748B);
  static const textDisabled = Color(0xFF94A3B8);
  static const border = Color(0xFFE2E8F0);
  static const borderStrong = Color(0xFFCBD5E1);

  // Semantic colours: text/icon colour on a tinted background.
  static const success = Color(0xFF12883E);
  static const successTint = Color(0xFFDCFCE7);
  static const successText = Color(0xFF15803D);
  static const warning = Color(0xFFB36205);
  static const warningTint = Color(0xFFFEF3C7);
  static const warningText = Color(0xFFB45309);
  static const danger = Color(0xFFB91C1C);
  static const dangerTint = Color(0xFFFEE2E2);
  static const dangerText = Color(0xFFB91C1C);
  static const pending = Color(0xFF7C3AED);
  static const pendingTint = Color(0xFFF5F3FF);
  static const pendingText = Color(0xFF6D28D9);
  static const info = Color(0xFF027DBC);
  static const infoTint = Color(0xFFE0F2FE);
  static const infoText = Color(0xFF0369A1);

  // Legacy names, mapped onto the palette above.
  static const accent = primary;
  static const highlight = primaryText;
  static const teal = secondary;
  static const silver = textMuted;
  static const surfaceHover = surfaceMuted;
  static const input = surface;
  static const primaryContainer = primaryTint;

  // Flat fills; gradients are no longer part of the design.
  static const backgroundGradient =
      LinearGradient(colors: [background, background]);
  static const primaryGradient = LinearGradient(colors: [primary, primary]);
  static const cardGradient = LinearGradient(colors: [surface, surface]);
  static const messageGradient =
      LinearGradient(colors: [primaryTint, primaryTint]);

  /// Readable text colour for a status colour shown on its own tint.
  static Color textOn(Color status) {
    if (status == success) return successText;
    if (status == warning) return warningText;
    if (status == danger) return dangerText;
    if (status == pending) return pendingText;
    if (status == info) return infoText;
    if (status == primary) return highlight;
    if (status == secondary) return const Color(0xFF0F766E);
    if (status == textMuted || status == textSecondary) return textSecondary;
    final hsl = HSLColor.fromColor(status);
    return hsl.withLightness((hsl.lightness * 0.55).clamp(0.0, 1.0)).toColor();
  }

  /// Tinted background for a status colour.
  static Color tintOf(Color status) {
    if (status == success) return successTint;
    if (status == warning) return warningTint;
    if (status == danger) return dangerTint;
    if (status == pending) return pendingTint;
    if (status == info) return infoTint;
    if (status == primary) return primaryTint;
    if (status == secondary) return secondaryTint;
    if (status == textMuted || status == textSecondary) return surfaceMuted;
    return status.withValues(alpha: 0.10);
  }
}

/// 4-point spacing scale. Use only these values.
class FcSpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 10.0;
  static const lg = 12.0;
  static const xl = 18.0;
  static const xxl = 24.0;
  static const xxxl = 36.0;

  /// Page padding for the available width.
  static double page(double width) => width >= 1024 ? 24 : (width >= 600 ? 18 : 16);
}

/// The four corner radii in the system.
class FcRadius {
  static const sm = 6.0; // badges, inputs
  static const md = 8.0; // buttons, nav items
  static const lg = 12.0; // cards, dialogs
  static const pill = 999.0; // avatars, progress bars
}

/// Screen-width breakpoints shared by every layout.
class FcBreakpoints {
  static const tablet = 600.0;
  static const desktop = 1024.0;
  static const wide = 1280.0;
}

class FitCoachTheme {
  static const fontFamily = 'Inter';

  static const systemUiOverlay = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: FitCoachColors.surface,
    systemNavigationBarIconBrightness: Brightness.dark,
  );

  static const _tabular = [FontFeature.tabularFigures()];

  /// Type roles: page title, section heading, card heading, body, label,
  /// caption and statistic. Screens use these instead of inline sizes.
  static TextTheme get textTheme => const TextTheme(
        // Statistic (large figure on stat cards).
        displaySmall: TextStyle(
            fontSize: 22, height: 28 / 22, fontWeight: FontWeight.w700,
            letterSpacing: -0.5, color: FitCoachColors.textPrimary, fontFeatures: _tabular),
        // Page title.
        headlineMedium: TextStyle(
            fontSize: 20, height: 26 / 20, fontWeight: FontWeight.w600,
            letterSpacing: -0.3, color: FitCoachColors.textPrimary),
        headlineSmall: TextStyle(
            fontSize: 17, height: 23 / 17, fontWeight: FontWeight.w700,
            letterSpacing: -0.3, color: FitCoachColors.textPrimary, fontFeatures: _tabular),
        // Section heading.
        titleLarge: TextStyle(
            fontSize: 15, height: 20 / 15, fontWeight: FontWeight.w600,
            letterSpacing: -0.2, color: FitCoachColors.textPrimary),
        // Card heading.
        titleMedium: TextStyle(
            fontSize: 14, height: 20 / 14, fontWeight: FontWeight.w600,
            letterSpacing: -0.1, color: FitCoachColors.textPrimary),
        titleSmall: TextStyle(
            fontSize: 12.5, height: 17 / 12.5, fontWeight: FontWeight.w600, color: FitCoachColors.textPrimary),
        // Body.
        bodyLarge: TextStyle(fontSize: 13, height: 19 / 13, color: FitCoachColors.textPrimary),
        bodyMedium: TextStyle(fontSize: 13, height: 19 / 13, color: FitCoachColors.textSecondary),
        // Caption.
        bodySmall: TextStyle(fontSize: 11.5, height: 15 / 11.5, color: FitCoachColors.textMuted),
        // Labels (buttons, form labels, table headers, badges).
        labelLarge: TextStyle(fontSize: 12.5, height: 17 / 12.5, fontWeight: FontWeight.w600),
        labelMedium: TextStyle(
            fontSize: 11.5, height: 15 / 11.5, fontWeight: FontWeight.w500, color: FitCoachColors.textSecondary),
        labelSmall: TextStyle(fontSize: 11, height: 14 / 11, fontWeight: FontWeight.w600, letterSpacing: 0.2),
      );

  static ThemeData get light {
    final scheme = ColorScheme.fromSeed(
      seedColor: FitCoachColors.primary,
      brightness: Brightness.light,
    ).copyWith(
      primary: FitCoachColors.primary,
      onPrimary: FitCoachColors.onPrimary,
      primaryContainer: FitCoachColors.primaryTint,
      onPrimaryContainer: FitCoachColors.highlight,
      secondary: FitCoachColors.secondary,
      onSecondary: Colors.white,
      secondaryContainer: FitCoachColors.primaryTint,
      onSecondaryContainer: FitCoachColors.highlight,
      tertiary: FitCoachColors.secondary,
      onTertiary: Colors.white,
      surface: FitCoachColors.surface,
      surfaceDim: FitCoachColors.background,
      surfaceBright: FitCoachColors.surface,
      surfaceContainerLowest: FitCoachColors.surface,
      surfaceContainerLow: FitCoachColors.background,
      surfaceContainer: FitCoachColors.surface,
      surfaceContainerHigh: FitCoachColors.surface,
      surfaceContainerHighest: FitCoachColors.surfaceMuted,
      onSurface: FitCoachColors.textPrimary,
      onSurfaceVariant: FitCoachColors.textSecondary,
      surfaceTint: Colors.transparent,
      error: FitCoachColors.danger,
      onError: Colors.white,
      outline: FitCoachColors.borderStrong,
      outlineVariant: FitCoachColors.border,
      inverseSurface: FitCoachColors.sidebar,
      onInverseSurface: FitCoachColors.sidebarText,
      shadow: const Color(0xFF0F172A),
    );
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      fontFamily: fontFamily,
      colorScheme: scheme,
      visualDensity: VisualDensity.compact,
    );
    final cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(FcRadius.lg),
      side: const BorderSide(color: FitCoachColors.border),
    );
    final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(FcRadius.md));
    const buttonText = TextStyle(fontFamily: fontFamily, fontSize: 12.5, fontWeight: FontWeight.w600);
    const buttonPadding = EdgeInsets.symmetric(horizontal: 12, vertical: 6);
    const buttonSize = Size(36, 34);
    InputBorder inputBorder(Color color, [double width = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(FcRadius.md),
          borderSide: BorderSide(color: color, width: width),
        );

    return base.copyWith(
      scaffoldBackgroundColor: FitCoachColors.background,
      textTheme: base.textTheme.merge(textTheme).apply(fontFamily: fontFamily),
      dividerColor: FitCoachColors.border,
      dividerTheme: const DividerThemeData(color: FitCoachColors.border, thickness: 1, space: 1),
      appBarTheme: const AppBarTheme(
        backgroundColor: FitCoachColors.surface,
        foregroundColor: FitCoachColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        toolbarHeight: 52,
        shape: Border(bottom: BorderSide(color: FitCoachColors.border)),
        systemOverlayStyle: systemUiOverlay,
        titleTextStyle: TextStyle(
            fontFamily: fontFamily, fontSize: 15.5, fontWeight: FontWeight.w600,
            color: FitCoachColors.textPrimary),
        iconTheme: IconThemeData(color: FitCoachColors.textSecondary, size: 19),
        actionsIconTheme: IconThemeData(color: FitCoachColors.textSecondary, size: 19),
      ),
      iconTheme: const IconThemeData(color: FitCoachColors.textSecondary, size: 17),
      cardTheme: CardThemeData(
        color: FitCoachColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: cardShape,
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: FitCoachColors.textMuted,
        textColor: FitCoachColors.textPrimary,
        titleTextStyle: TextStyle(
            fontFamily: fontFamily, fontSize: 12.5, fontWeight: FontWeight.w500,
            color: FitCoachColors.textPrimary),
        subtitleTextStyle: TextStyle(fontFamily: fontFamily, fontSize: 11, color: FitCoachColors.textMuted),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: FitCoachColors.surface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        suffixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        labelStyle: const TextStyle(fontFamily: fontFamily, color: FitCoachColors.textSecondary, fontSize: 12.5),
        floatingLabelStyle:
            const TextStyle(fontFamily: fontFamily, color: FitCoachColors.primary, fontWeight: FontWeight.w500),
        hintStyle: const TextStyle(fontFamily: fontFamily, color: FitCoachColors.textDisabled, fontSize: 12.5),
        helperStyle: const TextStyle(fontFamily: fontFamily, color: FitCoachColors.textMuted, fontSize: 12),
        errorStyle: const TextStyle(fontFamily: fontFamily, color: FitCoachColors.danger, fontSize: 12),
        prefixIconColor: FitCoachColors.textMuted,
        suffixIconColor: FitCoachColors.textMuted,
        border: inputBorder(FitCoachColors.borderStrong),
        enabledBorder: inputBorder(FitCoachColors.borderStrong),
        disabledBorder: inputBorder(FitCoachColors.border),
        focusedBorder: inputBorder(FitCoachColors.primary, 1.5),
        errorBorder: inputBorder(FitCoachColors.danger),
        focusedErrorBorder: inputBorder(FitCoachColors.danger, 1.5),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: FitCoachColors.primary,
          foregroundColor: FitCoachColors.onPrimary,
          disabledBackgroundColor: FitCoachColors.surfaceMuted,
          disabledForegroundColor: FitCoachColors.textDisabled,
          minimumSize: buttonSize,
          padding: buttonPadding,
          textStyle: buttonText,
          shape: buttonShape,
          elevation: 0,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: FitCoachColors.primary,
          foregroundColor: FitCoachColors.onPrimary,
          minimumSize: buttonSize,
          padding: buttonPadding,
          textStyle: buttonText,
          elevation: 0,
          shape: buttonShape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: FitCoachColors.textPrimary,
          backgroundColor: FitCoachColors.surface,
          disabledForegroundColor: FitCoachColors.textDisabled,
          minimumSize: buttonSize,
          padding: buttonPadding,
          textStyle: buttonText,
          side: const BorderSide(color: FitCoachColors.borderStrong),
          shape: buttonShape,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: FitCoachColors.primaryHover,
          minimumSize: const Size(36, 32),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          textStyle: buttonText,
          shape: buttonShape,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: FitCoachColors.textSecondary,
          shape: buttonShape,
        ),
      ),
      // Grey track with a white selected segment.
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          minimumSize: const WidgetStatePropertyAll(Size(0, 34)),
          textStyle: const WidgetStatePropertyAll(
              TextStyle(fontFamily: fontFamily, fontSize: 12.5, fontWeight: FontWeight.w600)),
          shape: WidgetStatePropertyAll(buttonShape),
          side: const WidgetStatePropertyAll(BorderSide(color: FitCoachColors.border)),
          backgroundColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.selected) ? FitCoachColors.surface : FitCoachColors.surfaceMuted),
          foregroundColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.selected) ? FitCoachColors.textPrimary : FitCoachColors.textMuted),
          overlayColor: const WidgetStatePropertyAll(Color(0x0D172033)),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: FitCoachColors.surface,
        selectedColor: FitCoachColors.primaryTint,
        checkmarkColor: FitCoachColors.primary,
        side: const BorderSide(color: FitCoachColors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FcRadius.md)),
        labelStyle: const TextStyle(
            fontFamily: fontFamily, color: FitCoachColors.textSecondary, fontSize: 12, fontWeight: FontWeight.w500),
        secondaryLabelStyle: const TextStyle(
            fontFamily: fontFamily, color: FitCoachColors.highlight, fontSize: 12, fontWeight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: FitCoachColors.primaryHover,
        unselectedLabelColor: FitCoachColors.textMuted,
        indicatorColor: FitCoachColors.primary,
        dividerColor: FitCoachColors.border,
        labelStyle: TextStyle(fontFamily: fontFamily, fontSize: 12.5, fontWeight: FontWeight.w600),
        unselectedLabelStyle: TextStyle(fontFamily: fontFamily, fontSize: 12.5, fontWeight: FontWeight.w500),
        indicatorSize: TabBarIndicatorSize.label,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: FitCoachColors.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: FitCoachColors.primaryTint,
        elevation: 0,
        height: 60,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: fontFamily,
            color: states.contains(WidgetState.selected) ? FitCoachColors.primary : FitCoachColors.textMuted,
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected) ? FitCoachColors.primary : FitCoachColors.textMuted,
            size: 20,
          ),
        ),
      ),
      navigationRailTheme: const NavigationRailThemeData(
        backgroundColor: FitCoachColors.sidebar,
        indicatorColor: FitCoachColors.primary,
        selectedIconTheme: IconThemeData(color: Colors.white, size: 22),
        unselectedIconTheme: IconThemeData(color: FitCoachColors.sidebarMuted, size: 22),
        selectedLabelTextStyle:
            TextStyle(fontFamily: fontFamily, color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
        unselectedLabelTextStyle: TextStyle(fontFamily: fontFamily, color: FitCoachColors.sidebarMuted, fontSize: 11),
      ),
      navigationDrawerTheme: const NavigationDrawerThemeData(
        backgroundColor: FitCoachColors.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: FitCoachColors.primaryTint,
      ),
      drawerTheme: const DrawerThemeData(
        backgroundColor: FitCoachColors.surface,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: FitCoachColors.surface,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: FitCoachColors.borderStrong,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(FcRadius.lg)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: FitCoachColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FcRadius.lg)),
        titleTextStyle: const TextStyle(
            fontFamily: fontFamily, fontSize: 15, fontWeight: FontWeight.w600, color: FitCoachColors.textPrimary),
        contentTextStyle:
            const TextStyle(fontFamily: fontFamily, fontSize: 12.5, height: 1.5, color: FitCoachColors.textSecondary),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: FitCoachColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(FcRadius.md),
          side: const BorderSide(color: FitCoachColors.border),
        ),
        textStyle: const TextStyle(fontFamily: fontFamily, fontSize: 12.5, color: FitCoachColors.textPrimary),
      ),
      menuTheme: const MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(FitCoachColors.surface),
          surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: FitCoachColors.sidebar, borderRadius: BorderRadius.circular(FcRadius.sm)),
        textStyle: const TextStyle(fontFamily: fontFamily, fontSize: 12, color: Colors.white),
        waitDuration: const Duration(milliseconds: 400),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected) ? Colors.white : FitCoachColors.borderStrong),
        trackColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected) ? FitCoachColors.primary : FitCoachColors.surfaceMuted),
        trackOutlineColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected) ? FitCoachColors.primary : FitCoachColors.borderStrong),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        side: const BorderSide(color: FitCoachColors.borderStrong, width: 1.5),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: FitCoachColors.primary,
        selectionColor: FitCoachColors.primary.withValues(alpha: 0.2),
        selectionHandleColor: FitCoachColors.primary,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: FitCoachColors.primary,
        linearTrackColor: FitCoachColors.surfaceMuted,
        circularTrackColor: Colors.transparent,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: FitCoachColors.textPrimary,
        behavior: SnackBarBehavior.floating,
        elevation: 4,
        contentTextStyle: const TextStyle(fontFamily: fontFamily, fontSize: 12.5, color: Colors.white),
        actionTextColor: const Color(0xFFFFA48C),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FcRadius.md)),
        width: null,
      ),
      dataTableTheme: const DataTableThemeData(
        headingTextStyle: TextStyle(
            fontFamily: fontFamily, fontSize: 12, fontWeight: FontWeight.w600, color: FitCoachColors.textMuted),
        dataTextStyle: TextStyle(fontFamily: fontFamily, fontSize: 13, color: FitCoachColors.textPrimary),
        headingRowColor: WidgetStatePropertyAll(FitCoachColors.surfaceMuted),
        dividerThickness: 1,
      ),
    );
  }
}

import 'package:flutter/material.dart';

/// Light-Only Atmospheric Misty Purple design system for deepsound.
class AppColors {
  AppColors._();

  static const bg = Color(0xFFF7F5FB);
  static const bgElevated = Color(0xFFFFFFFF);
  static const bgCard = Color(0xFFFFFFFF);
  static const bgCardHover = Color(0xFFF3F1F7);
  static const border = Color(0xFFE6E1F0);
  static const hairline = border;
  static const borderFocus = Color(0xFF4B357A);

  static const textPrimary = Color(0xFF14121A);
  static const textSecondary = Color(0xFF6C677A);
  static const textMuted = Color(0xFF8A8499);
  static const muted = textSecondary;

  static const accent = Color(0xFF4B357A);
  static const accentSoft = Color(0xFFECE6F6);
  static const obsidian = Color(0xFF121117);
  static const stopCrimson = Color(0xFFE04F3E);
  static const coral = Color(0xFFE56B45);
  static const coralSoft = Color(0xFFFDECE8);
  static const highlightPurple = Color(0xFF6742B8);
  static const violet = highlightPurple;
  static const pillSoft = Color(0xFFF3F1F7);

  static const mint = Color(0xFF16A36A);
  static const mintSoft = Color(0xFFE5F6EE);
  static const amber = Color(0xFFD97706);

  static const speakerUnassignedBg = Color(0xFFDCE4FA);
  static const speakerUnassignedFg = Color(0xFF3B5CCC);

  static const gradientTop = Color(0xFFFCFBFD);
  static const gradientBottom = Color(0xFFAA9BC5);

  /// Soft Mist vertical gradient for home, library, detail, settings & device pages.
  static const softMistGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color(0xFFFCFBFD),
      Color(0xFFF8F6FC),
      Color(0xFFE2DAEE),
      Color(0xFFAA9BC5),
    ],
    stops: [0.0, 0.54, 0.85, 1.0],
  );

  /// Strong Mist vertical gradient for the live recording canvas.
  static const strongMistGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color(0xFFFCFBFD),
      Color(0xFFF7F5FB),
      Color(0xFFC4B8D8),
      Color(0xFF564573),
    ],
    stops: [0.0, 0.34, 0.72, 1.0],
  );

  /// Hero device banner gradient.
  static const bannerGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xFF9C84C9),
      Color(0xFF684EA3),
      Color(0xFF4B357A),
    ],
    stops: [0.0, 0.52, 1.0],
  );

  /// Plum-tinted soft drop shadow for frosted cards on light surfaces.
  static List<BoxShadow> get cardShadow => [
    BoxShadow(
      color: accent.withValues(alpha: 0.08),
      blurRadius: 20,
      offset: const Offset(0, 6),
    ),
    BoxShadow(
      color: textPrimary.withValues(alpha: 0.03),
      blurRadius: 4,
      offset: const Offset(0, 1),
    ),
  ];

  /// Elevated shadow for floating bottom nav capsule and modal surfaces.
  static List<BoxShadow> get floatShadow => [
    BoxShadow(
      color: accent.withValues(alpha: 0.16),
      blurRadius: 28,
      offset: const Offset(0, 10),
    ),
    BoxShadow(
      color: textPrimary.withValues(alpha: 0.06),
      blurRadius: 8,
      offset: const Offset(0, 2),
    ),
  ];
}

class AppTheme {
  static ThemeData get light {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: AppColors.bg,
      colorScheme: const ColorScheme.light(
        surface: AppColors.bgElevated,
        primary: AppColors.accent,
        secondary: AppColors.highlightPurple,
        error: AppColors.stopCrimson,
        onPrimary: Colors.white,
        onSurface: AppColors.textPrimary,
        outline: AppColors.border,
        primaryContainer: AppColors.accentSoft,
        onPrimaryContainer: AppColors.accent,
      ),
    );

    return base.copyWith(
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
          letterSpacing: -0.3,
        ),
        iconTheme: IconThemeData(color: AppColors.textPrimary),
      ),
      textTheme: const TextTheme(
        displayLarge: TextStyle(
          fontSize: 34,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
          letterSpacing: -1,
          height: 1.1,
        ),
        headlineMedium: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
          letterSpacing: -0.4,
        ),
        titleLarge: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
          letterSpacing: -0.2,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
        ),
        bodyLarge: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          color: AppColors.textPrimary,
          height: 1.45,
        ),
        bodyMedium: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w400,
          color: AppColors.textSecondary,
          height: 1.4,
        ),
        labelLarge: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
          color: AppColors.textPrimary,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.accent,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.accent,
          side: const BorderSide(color: AppColors.border),
          backgroundColor: AppColors.bgCard.withValues(alpha: 0.9),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return AppColors.accent;
            }
            return AppColors.pillSoft;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return Colors.white;
            }
            return AppColors.textSecondary;
          }),
          side: const WidgetStatePropertyAll(
            BorderSide(color: AppColors.border),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.bgCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.bgCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.border,
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.obsidian,
        contentTextStyle: const TextStyle(color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        behavior: SnackBarBehavior.floating,
        elevation: 6,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.bg,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.accent, width: 1.5),
        ),
      ),
      dropdownMenuTheme: const DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(AppColors.bgCard),
        ),
      ),
    );
  }

  /// Light-only design system: dark aliases directly to light.
  static ThemeData get dark => light;
}

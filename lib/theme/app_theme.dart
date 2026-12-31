import 'package:material_ui/material_ui.dart';

import '../models/vault_models.dart';

/// Typed ThemeExtension carrying LockDX's Artificial AI Mix Colour tokens
/// for both Dark Mode (Matte Obsidian + Neon AI Mix) and Light Mode (Soft Pearl + Vibrant AI Mix).
@immutable
class AiMixColors extends ThemeExtension<AiMixColors> {
  const AiMixColors({
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.blue,
    required this.purple,
    required this.cyan,
    required this.pink,
    required this.success,
    required this.warning,
    required this.danger,
  });

  final Color background;
  final Color surface;
  final Color surfaceElevated;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color blue;
  final Color purple;
  final Color cyan;
  final Color pink;
  final Color success;
  final Color warning;
  final Color danger;

  LinearGradient get brandGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[blue, purple, cyan, pink],
  );

  LinearGradient get buttonGradient => LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: <Color>[blue, purple, pink],
  );

  LinearGradient get borderGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[
      blue.withValues(alpha: 0.72),
      purple.withValues(alpha: 0.72),
      cyan.withValues(alpha: 0.65),
      pink.withValues(alpha: 0.68),
    ],
  );

  LinearGradient categoryGradient(PasswordCategory category) {
    switch (category) {
      case PasswordCategory.google:
        return LinearGradient(colors: <Color>[blue, cyan]);
      case PasswordCategory.social:
        return LinearGradient(colors: <Color>[pink, purple]);
      case PasswordCategory.banking:
        return LinearGradient(colors: <Color>[cyan, blue]);
      case PasswordCategory.work:
        return LinearGradient(colors: <Color>[purple, blue]);
      case PasswordCategory.shopping:
        return LinearGradient(colors: <Color>[pink, const Color(0xFFF97316)]);
      case PasswordCategory.other:
        return LinearGradient(colors: <Color>[blue, purple, pink]);
    }
  }

  LinearGradient vaultTypeGradient(VaultItemType type) {
    switch (type) {
      case VaultItemType.document:
        return LinearGradient(colors: <Color>[blue, purple]);
      case VaultItemType.photo:
        return LinearGradient(colors: <Color>[cyan, blue]);
      case VaultItemType.video:
        return LinearGradient(colors: <Color>[pink, purple]);
      case VaultItemType.apk:
        return LinearGradient(colors: <Color>[const Color(0xFF10B981), cyan]);
      case VaultItemType.other:
        return LinearGradient(colors: <Color>[purple, pink]);
    }
  }

  Color folderColor(String key) {
    switch (key) {
      case 'purple':
        return purple;
      case 'cyan':
        return cyan;
      case 'pink':
        return pink;
      case 'blue':
      default:
        return blue;
    }
  }

  static const AiMixColors dark = AiMixColors(
    background: Color(0xFF0B0D14),
    surface: Color(0xFF131622),
    surfaceElevated: Color(0xFF1A1E2E),
    border: Color(0xFF24293D),
    textPrimary: Color(0xFFF5F7FF),
    textSecondary: Color(0xFF96A0B5),
    blue: Color(0xFF00A3FF),
    purple: Color(0xFF8B5CF6),
    cyan: Color(0xFF00F5D4),
    pink: Color(0xFFFF2E97),
    success: Color(0xFF10E5A3),
    warning: Color(0xFFFBBF24),
    danger: Color(0xFFFF4D6D),
  );

  static const AiMixColors light = AiMixColors(
    background: Color(0xFFF4F6FC),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFEEF2FB),
    border: Color(0xFFDCE3F2),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF52607A),
    blue: Color(0xFF2563EB),
    purple: Color(0xFF7C3AED),
    cyan: Color(0xFF0891B2),
    pink: Color(0xFFDB2777),
    success: Color(0xFF059669),
    warning: Color(0xFFD97706),
    danger: Color(0xFFE11D48),
  );

  @override
  AiMixColors copyWith({
    Color? background,
    Color? surface,
    Color? surfaceElevated,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? blue,
    Color? purple,
    Color? cyan,
    Color? pink,
    Color? success,
    Color? warning,
    Color? danger,
  }) {
    return AiMixColors(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      border: border ?? this.border,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      blue: blue ?? this.blue,
      purple: purple ?? this.purple,
      cyan: cyan ?? this.cyan,
      pink: pink ?? this.pink,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
    );
  }

  @override
  AiMixColors lerp(ThemeExtension<AiMixColors>? other, double t) {
    if (other is! AiMixColors) return this;
    return AiMixColors(
      background: Color.lerp(background, other.background, t) ?? background,
      surface: Color.lerp(surface, other.surface, t) ?? surface,
      surfaceElevated:
          Color.lerp(surfaceElevated, other.surfaceElevated, t) ??
          surfaceElevated,
      border: Color.lerp(border, other.border, t) ?? border,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t) ?? textPrimary,
      textSecondary:
          Color.lerp(textSecondary, other.textSecondary, t) ?? textSecondary,
      blue: Color.lerp(blue, other.blue, t) ?? blue,
      purple: Color.lerp(purple, other.purple, t) ?? purple,
      cyan: Color.lerp(cyan, other.cyan, t) ?? cyan,
      pink: Color.lerp(pink, other.pink, t) ?? pink,
      success: Color.lerp(success, other.success, t) ?? success,
      warning: Color.lerp(warning, other.warning, t) ?? warning,
      danger: Color.lerp(danger, other.danger, t) ?? danger,
    );
  }
}

extension AiMixThemeLookup on BuildContext {
  AiMixColors get aiColors =>
      Theme.of(this).extension<AiMixColors>() ??
      (Theme.of(this).brightness == Brightness.dark
          ? AiMixColors.dark
          : AiMixColors.light);
}

class AppTheme {
  AppTheme._();

  static ThemeData get darkTheme =>
      _buildTheme(Brightness.dark, AiMixColors.dark);
  static ThemeData get lightTheme =>
      _buildTheme(Brightness.light, AiMixColors.light);

  static ThemeData _buildTheme(Brightness brightness, AiMixColors c) {
    final isDark = brightness == Brightness.dark;
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: c.blue,
      onPrimary: Colors.white,
      secondary: c.purple,
      onSecondary: Colors.white,
      tertiary: c.cyan,
      onTertiary: isDark ? const Color(0xFF071318) : Colors.white,
      error: c.danger,
      onError: Colors.white,
      surface: c.surface,
      onSurface: c.textPrimary,
      surfaceContainerHighest: c.surfaceElevated,
      onSurfaceVariant: c.textSecondary,
      outline: c.border,
      outlineVariant: c.border.withValues(alpha: 0.7),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: c.background,
      canvasColor: c.background,
      extensions: <ThemeExtension<dynamic>>[c],
      appBarTheme: AppBarTheme(
        backgroundColor: c.background,
        foregroundColor: c.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: c.textPrimary,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: c.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: c.border, width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: c.border, width: 1),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surfaceElevated,
        hintStyle: TextStyle(color: c.textSecondary, fontSize: 14),
        labelStyle: TextStyle(color: c.textSecondary, fontSize: 14),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.blue, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.danger),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark
            ? const Color(0xFF1F2438)
            : const Color(0xFF0F172A),
        contentTextStyle: const TextStyle(
          color: Color(0xFFF5F7FF),
          fontSize: 13.5,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.white;
          return c.textSecondary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return c.purple;
          return c.surfaceElevated;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.transparent;
          return c.border;
        }),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: c.textSecondary,
        textColor: c.textPrimary,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.surface,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: c.border),
        ),
      ),
      textTheme: TextTheme(
        headlineMedium: TextStyle(
          color: c.textPrimary,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.6,
        ),
        titleLarge: TextStyle(
          color: c.textPrimary,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
        titleMedium: TextStyle(
          color: c.textPrimary,
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: TextStyle(color: c.textPrimary),
        bodyMedium: TextStyle(color: c.textPrimary),
        bodySmall: TextStyle(color: c.textSecondary),
        labelLarge: TextStyle(
          color: c.textPrimary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

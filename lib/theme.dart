import 'package:flutter/material.dart';
import 'core/config/app_prefs.dart';
import 'shared/ui/kit.dart' show UiTokens, QxGlass, buildQxGlass;

/// 外观模式。
enum ThemeModePref { system, light, dark }

/// 种子色：绯红。所有色调由 Material 3 从这一颗种子派生。
const Color kSeedColor = Color(0xFFE5484D);

/// 常用间距（8pt 栅格）。
class Spacing {
  Spacing._();
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
}

/// 标准 Material 3 主题。
ThemeData buildAppTheme(Brightness brightness) {
  final ColorScheme scheme = ColorScheme.fromSeed(
    seedColor: kSeedColor,
    brightness: brightness,
  );
  final QxGlass glass = buildQxGlass();
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    extensions: <ThemeExtension<dynamic>>[glass],
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 1,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: UiTokens.t20,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
      ),
    ),
    cardTheme: CardTheme(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    chipTheme: ChipThemeData(
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(UiTokens.rXs)),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      labelStyle: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 68,
      backgroundColor: scheme.surfaceContainer,
      indicatorColor: scheme.secondaryContainer,
      elevation: 0,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (Set<WidgetState> s) => TextStyle(
          fontSize: 12,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w500,
          color: s.contains(WidgetState.selected)
              ? scheme.onSurface
              : scheme.onSurfaceVariant,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      hintStyle: TextStyle(color: scheme.onSurfaceVariant),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.primary, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant,
      thickness: 1,
      space: 1,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      showDragHandle: true,
      elevation: 0,
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: scheme.primary,
      inactiveTrackColor: scheme.surfaceContainerHighest,
      thumbColor: scheme.primary,
      trackHeight: 3,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith<Color>(
        (Set<WidgetState> s) => s.contains(WidgetState.selected) ? scheme.primary : scheme.outline,
      ),
      trackColor: WidgetStateProperty.resolveWith<Color>(
        (Set<WidgetState> s) => s.contains(WidgetState.selected)
            ? scheme.primary.withValues(alpha: 0.42)
            : scheme.surfaceContainerHighest,
      ),
    ),
  );
}

/// 外观状态：深浅模式，持久化到 SharedPreferences。
class ThemeState extends ChangeNotifier {
  ThemeModePref _mode = ThemeModePref.system;
  Brightness _platform = Brightness.dark;

  ThemeModePref get mode => _mode;
  Brightness get platform => _platform;

  Future<void> load(Brightness platform) async {
    _platform = platform;
    final int mi = await AppPrefs.themeModeRaw();
    _mode = (mi >= 0 && mi < ThemeModePref.values.length)
        ? ThemeModePref.values[mi]
        : ThemeModePref.system;
    Brand.sync(effectiveBrightness(_mode, _platform));
    notifyListeners();
  }

  void syncPlatform(Brightness b) {
    if (b == _platform) return;
    _platform = b;
    Brand.sync(effectiveBrightness(_mode, _platform));
    notifyListeners();
  }

  Future<void> setMode(ThemeModePref m) async {
    _mode = m;
    await AppPrefs.setThemeModeRaw(m.index);
    notifyListeners();
  }
}

/// 由模式与系统亮度算出实际亮度。
Brightness effectiveBrightness(ThemeModePref mode, Brightness platform) {
  return mode == ThemeModePref.dark ||
          (mode == ThemeModePref.system && platform == Brightness.dark)
      ? Brightness.dark
      : Brightness.light;
}

/// 兼容层：把历史代码里的 `Brand.xxx` 映射到标准 MD3 色值。
/// 新代码请直接用 `Theme.of(context).colorScheme`。
class Brand {
  static Brightness _brightness = Brightness.dark;

  static ColorScheme get _scheme => ColorScheme.fromSeed(
        seedColor: kSeedColor,
        brightness: _brightness,
      );

  /// 切换外观时由 ThemeState 同步。
  static void sync(Brightness b) => _brightness = b;

  static Color get bg => _scheme.surface;
  static Color get surface => _scheme.surface;
  static Color get surfaceHigh => _scheme.surfaceContainerHigh;
  static Color get card => _scheme.surfaceContainerLow;
  static Color get text => _scheme.onSurface;
  static Color get sub => _scheme.onSurfaceVariant;
  static Color get faint => _scheme.outline;
  static Color get line => _scheme.outlineVariant;
  static Color get danger => _scheme.error;
  static Color get accent => _scheme.primary;
  static Color get accentSoft => _scheme.primaryContainer;
  static Color get onAccent => _scheme.onPrimary;
  static Color get onImage => Colors.white;
  static Color get gold => _scheme.primary;
  static Color get goldDeep => _scheme.primary;
  static Color get ink => _scheme.onPrimary;
  static Color get blue => _scheme.onSurfaceVariant;
  static Color get surfaceContainerLowest => _scheme.surfaceContainerLowest;
  static Color get surfaceContainerLow => _scheme.surfaceContainerLow;
  static Color get surfaceContainer => _scheme.surfaceContainer;
  static Color get surfaceContainerHigh => _scheme.surfaceContainerHigh;
  static Color get surfaceContainerHighest => _scheme.surfaceContainerHighest;
  static Color get primaryContainer => _scheme.primaryContainer;
  static Color get onPrimaryContainer => _scheme.onPrimaryContainer;
  static Color get secondaryContainer => _scheme.secondaryContainer;
  static Color get onSecondaryContainer => _scheme.onSecondaryContainer;
  static Color get tertiaryContainer => _scheme.tertiaryContainer;
  static Color get onTertiaryContainer => _scheme.onTertiaryContainer;
  static Color get onSurfaceVariant => _scheme.onSurfaceVariant;
  static Color get outlineVariant => _scheme.outlineVariant;
  static bool get isDark => _brightness == Brightness.dark;

  static LinearGradient get hero =>
      LinearGradient(colors: <Color>[bg, bg]);
  static LinearGradient get goldGradient =>
      LinearGradient(colors: <Color>[accent, accent]);
  static LinearGradient get coolGradient =>
      LinearGradient(colors: <Color>[surfaceHigh, surfaceHigh]);
  static LinearGradient get posterFade => const LinearGradient(
        colors: <Color>[Color(0x00000000), Color(0x66000000), Color(0xCC000000)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      );
  static List<BoxShadow> get softShadow => const <BoxShadow>[];
  static List<BoxShadow> get goldShadow => const <BoxShadow>[];
}

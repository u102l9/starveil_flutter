import 'package:flutter/material.dart';
import 'core/config/app_prefs.dart';
import 'shared/ui/kit.dart' show UiTokens, QxGlass, buildQxGlass;

/// 外观模式。
enum ThemeModePref { system, light, dark }

/// 唯一强调色：绯红。只给当前焦点与主按钮，其余层级全靠中性明度差。
const Color kSeedColor = Color(0xFFE5484D);

/// 中性色板：背景不是纯黑，层级靠明度差拉开，不用阴影与描边。
class QxPalette {
  const QxPalette._();

  static const Color darkBg = Color(0xFF0E0F12);
  static const Color darkLevel1 = Color(0xFF15171B);
  static const Color darkLevel2 = Color(0xFF1A1D22);
  static const Color darkLevel3 = Color(0xFF22252B);
  static const Color darkLevel4 = Color(0xFF2B2F36);
  static const Color darkText = Color(0xFFF2F3F5);
  static const Color darkSub = Color(0xFFA2A7AF);
  static const Color darkFaint = Color(0xFF6B727C);
  static const Color darkLine = Color(0xFF272A30);

  static const Color lightBg = Color(0xFFF6F7F9);
  static const Color lightLevel1 = Color(0xFFFFFFFF);
  static const Color lightLevel2 = Color(0xFFEFF1F4);
  static const Color lightLevel3 = Color(0xFFE6E9EE);
  static const Color lightLevel4 = Color(0xFFDCE0E7);
  static const Color lightText = Color(0xFF14161A);
  static const Color lightSub = Color(0xFF5A6069);
  static const Color lightFaint = Color(0xFF8A9099);
  static const Color lightLine = Color(0xFFE2E5EA);

  static const Color accent = Color(0xFFE5484D);
  static const Color onAccent = Color(0xFFFFFFFF);
  static const Color accentContainerDark = Color(0xFF3A2022);
  static const Color accentContainerLight = Color(0xFFFBE7E7);

  static ColorScheme scheme(Brightness b) {
    final bool dark = b == Brightness.dark;
    return ColorScheme(
      brightness: b,
      primary: accent,
      onPrimary: onAccent,
      primaryContainer: dark ? accentContainerDark : accentContainerLight,
      onPrimaryContainer: dark ? const Color(0xFFFFD9D9) : const Color(0xFF7A1F22),
      secondary: dark ? darkSub : lightSub,
      onSecondary: dark ? darkBg : lightBg,
      secondaryContainer: dark ? darkLevel3 : lightLevel3,
      onSecondaryContainer: dark ? darkText : lightText,
      tertiary: accent,
      onTertiary: onAccent,
      tertiaryContainer: dark ? accentContainerDark : accentContainerLight,
      onTertiaryContainer: dark ? darkText : lightText,
      error: const Color(0xFFE5484D),
      onError: onAccent,
      errorContainer: dark ? accentContainerDark : accentContainerLight,
      onErrorContainer: dark ? darkText : lightText,
      surface: dark ? darkBg : lightBg,
      onSurface: dark ? darkText : lightText,
      surfaceContainerLowest: dark ? darkBg : lightLevel1,
      surfaceContainerLow: dark ? darkLevel1 : lightLevel1,
      surfaceContainer: dark ? darkLevel2 : lightLevel2,
      surfaceContainerHigh: dark ? darkLevel3 : lightLevel3,
      surfaceContainerHighest: dark ? darkLevel4 : lightLevel4,
      onSurfaceVariant: dark ? darkSub : lightSub,
      outline: dark ? darkFaint : lightFaint,
      outlineVariant: dark ? darkLine : lightLine,
      shadow: Colors.transparent,
      scrim: dark ? const Color(0x99000000) : const Color(0x66000000),
      inverseSurface: dark ? lightBg : darkBg,
      onInverseSurface: dark ? lightText : darkText,
      inversePrimary: dark ? const Color(0xFF7A1F22) : const Color(0xFFFFD9D9),
      surfaceTint: Colors.transparent,
    );
  }
}

/// 常用间距：只走 4/8/12/16/24/32。
class Spacing {
  Spacing._();
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// 统一字阶：11/12 辅助，14 正文，16~18 区块标题，20~24 片名。
TextTheme _textTheme(ColorScheme scheme) {
  TextStyle t(double size, FontWeight w, Color c) => TextStyle(
        fontSize: size,
        fontWeight: w,
        color: c,
        height: 1.45,
        leadingDistribution: TextLeadingDistribution.even,
      );
  final Color text = scheme.onSurface;
  final Color sub = scheme.onSurfaceVariant;
  return TextTheme(
    displaySmall: t(UiTokens.t24, FontWeight.w600, text),
    headlineMedium: t(UiTokens.t20, FontWeight.w600, text),
    titleLarge: t(UiTokens.t18, FontWeight.w600, text),
    titleMedium: t(UiTokens.t16, FontWeight.w600, text),
    titleSmall: t(UiTokens.t14, FontWeight.w600, text),
    bodyLarge: t(UiTokens.t14, FontWeight.w400, text),
    bodyMedium: t(UiTokens.t14, FontWeight.w400, text),
    bodySmall: t(UiTokens.t12, FontWeight.w400, sub),
    labelLarge: t(UiTokens.t14, FontWeight.w500, text),
    labelMedium: t(UiTokens.t12, FontWeight.w500, sub),
    labelSmall: t(UiTokens.t11, FontWeight.w400, sub),
  );
}

/// 标准 Material 3 主题：中性底 + 单一强调色，无阴影 / 无渐变 / 无玻璃层。
ThemeData buildAppTheme(Brightness brightness) {
  final ColorScheme scheme = QxPalette.scheme(brightness);
  final QxGlass glass = buildQxGlass();
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    canvasColor: scheme.surface,
    textTheme: _textTheme(scheme),
    extensions: <ThemeExtension<dynamic>>[glass],
    splashFactory: InkSparkle.splashFactory,
    focusColor: scheme.primary.withOpacity(0.16),
    hoverColor: scheme.onSurface.withOpacity(0.05),
    highlightColor: Colors.transparent,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: Spacing.lg,
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: UiTokens.t18,
        fontWeight: FontWeight.w600,
      ),
    ),
    cardTheme: CardTheme(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(UiTokens.rMd)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: scheme.surfaceContainer,
      selectedColor: scheme.primary,
      side: BorderSide.none,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(UiTokens.rXs)),
      padding: const EdgeInsets.symmetric(horizontal: Spacing.md, vertical: Spacing.sm),
      labelStyle: TextStyle(fontSize: UiTokens.t12, color: scheme.onSurfaceVariant),
      secondaryLabelStyle: TextStyle(fontSize: UiTokens.t12, color: scheme.onPrimary),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 64,
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.surfaceContainerHigh,
      elevation: 0,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (Set<WidgetState> st) => TextStyle(
          fontSize: UiTokens.t11,
          fontWeight: st.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w400,
          color: st.contains(WidgetState.selected)
              ? scheme.onSurface
              : scheme.onSurfaceVariant,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (Set<WidgetState> st) => IconThemeData(
          size: 24,
          color: st.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant,
        ),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surface,
      elevation: 0,
      indicatorColor: scheme.surfaceContainerHigh,
      selectedIconTheme: IconThemeData(size: 24, color: scheme.primary),
      unselectedIconTheme: IconThemeData(size: 24, color: scheme.onSurfaceVariant),
      selectedLabelTextStyle: TextStyle(fontSize: UiTokens.t12, color: scheme.onSurface),
      unselectedLabelTextStyle: TextStyle(fontSize: UiTokens.t12, color: scheme.onSurfaceVariant),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerLow,
      hintStyle: TextStyle(fontSize: UiTokens.t14, color: scheme.onSurfaceVariant),
      contentPadding: const EdgeInsets.symmetric(horizontal: Spacing.lg, vertical: Spacing.md),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(UiTokens.rXs),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(UiTokens.rXs),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(UiTokens.rXs),
        borderSide: BorderSide(color: scheme.primary, width: 1),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(UiTokens.rXs)),
        padding: const EdgeInsets.symmetric(horizontal: Spacing.xl, vertical: Spacing.md),
        textStyle: TextStyle(fontSize: UiTokens.t14, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(UiTokens.rXs)),
        side: BorderSide(color: scheme.outlineVariant),
        padding: const EdgeInsets.symmetric(horizontal: Spacing.xl, vertical: Spacing.md),
        textStyle: TextStyle(fontSize: UiTokens.t14, fontWeight: FontWeight.w500),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(UiTokens.rXs)),
        textStyle: TextStyle(fontSize: UiTokens.t12, fontWeight: FontWeight.w500),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(UiTokens.rXs)),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant,
      thickness: 1,
      space: 1,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      showDragHandle: false,
      elevation: 0,
      backgroundColor: scheme.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
              top: Radius.circular(UiTokens.rMd))),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: scheme.primary,
      inactiveTrackColor: scheme.surfaceContainerHighest,
      thumbColor: scheme.primary,
      trackHeight: 2,
      overlayShape: SliderComponentShape.noOverlay,
    ),
    dialogTheme: DialogTheme(
      backgroundColor: scheme.surfaceContainerLow,
      elevation: 0,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(UiTokens.rMd)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith<Color>(
        (Set<WidgetState> st) => st.contains(WidgetState.selected)
            ? scheme.primary
            : scheme.outline,
      ),
      trackColor: WidgetStateProperty.resolveWith<Color>(
        (Set<WidgetState> st) => st.contains(WidgetState.selected)
            ? scheme.primary.withOpacity(0.4)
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

  static ColorScheme get _scheme => QxPalette.scheme(_brightness);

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
  /// 沉浸式主推位遮罩：只压暗背景图，不做发光 / 玻璃。
  static LinearGradient get posterFade => const LinearGradient(
        colors: <Color>[Color(0x00000000), Color(0x66000000), Color(0xE60E0F12)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      );
  static List<BoxShadow> get softShadow => const <BoxShadow>[];
  static List<BoxShadow> get goldShadow => const <BoxShadow>[];
}

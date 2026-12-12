import 'package:flutter/material.dart';
import 'core/config/app_prefs.dart';
import 'shared/ui/kit.dart' show UiTokens, QxGlass, buildQxGlass;

/// 外观偏好。
enum ThemeModePref { system, light, dark }

/// 强调色预设：同一套中性色阶，换一个 accent 就是另一套气质。
enum AccentPreset {
  crimson('绯红', 0xFFE5484D),
  indigo('靛蓝', 0xFF4C6EF5),
  forest('墨绿', 0xFF2F855A),
  clay('赤陶', 0xFFC05F3C),
  plum('绛紫', 0xFF8B5FBF);

  const AccentPreset(this.label, this.value);
  final String label;
  final int value;
  Color get color => Color(value);
}

/// 一整套可运行时替换的色板。
///
/// 中性色阶分浅/深两套（深色不是简单反色：重新压了饱和度与对比度），
/// accent 只用于主操作、选中态与关键数字，其余全走中性色。
class Palette {
  const Palette({
    required this.isDark,
    required this.bg,
    required this.surface,
    required this.surfaceHigh,
    required this.card,
    required this.text,
    required this.sub,
    required this.faint,
    required this.line,
    required this.danger,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.onImage,
    required this.posterFade,
    required this.hero,
    required this.goldGradient,
    required this.coolGradient,
    required this.softShadow,
    required this.goldShadow,
    // Material 3 tonal 层（Kazumi 的分组卡片 / 磁贴 / 选中态全部靠这些）
    required this.surfaceContainerLowest,
    required this.surfaceContainerLow,
    required this.surfaceContainer,
    required this.surfaceContainerHigh,
    required this.surfaceContainerHighest,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.secondaryContainer,
    required this.onSecondaryContainer,
    required this.tertiaryContainer,
    required this.onTertiaryContainer,
    required this.onSurfaceVariant,
    required this.outlineVariant,
  });

  final bool isDark;
  final Color bg;
  final Color surface;
  final Color surfaceHigh;
  final Color card;
  final Color text;
  final Color sub;
  final Color faint;
  final Color line;
  final Color danger;
  final Color accent;
  final Color accentSoft;
  final Color onAccent;
  /// 叠在真实图片/海报上的文字，深浅主题下都用白
  final Color onImage;
  final LinearGradient hero;
  final LinearGradient goldGradient;
  final LinearGradient coolGradient;
  final LinearGradient posterFade;
  final List<BoxShadow> softShadow;
  final List<BoxShadow> goldShadow;
  final Color surfaceContainerLowest;
  final Color surfaceContainerLow;
  final Color surfaceContainer;
  final Color surfaceContainerHigh;
  final Color surfaceContainerHighest;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color secondaryContainer;
  final Color onSecondaryContainer;
  final Color tertiaryContainer;
  final Color onTertiaryContainer;
  final Color onSurfaceVariant;
  final Color outlineVariant;

  Color get gold => accent;
  Color get goldDeep => accent;
  Color get ink => onAccent;
  Color get blue => sub;
  Color get accentText => accent;

  /// 图片上的暗色遮罩（功能性，不是装饰渐变）
  static const LinearGradient _posterFade = LinearGradient(
    colors: <Color>[Color(0x00000000), Color(0x66000000), Color(0xCC000000)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );
}

Palette buildPalette(bool dark, AccentPreset preset) {
  final Color accent = preset.color;
  final Color accentSoft = dark
      ? Color.alphaBlend(accent.withOpacity(0.16), const Color(0xFF15181E))
      : Color.alphaBlend(accent.withOpacity(0.10), const Color(0xFFF7F6F3));
  final Color onAccent = dark ? const Color(0xFF14161A) : Colors.white;

  if (!dark) {
    // 浅色：暖白纸感，不是纯白；文字用近黑而不是灰
    return Palette(
      isDark: false,
      bg: const Color(0xFFF7F6F3),
      surface: const Color(0xFFFFFFFF),
      surfaceHigh: const Color(0xFFF0EFEC),
      card: const Color(0xFFFFFFFF),
      text: const Color(0xFF1B1D21),
      sub: const Color(0xFF5F646D),
      faint: const Color(0xFF8E939C),
      line: const Color(0x1A000000),
      danger: const Color(0xFFB4463C),
      accent: accent,
      accentSoft: accentSoft,
      onAccent: onAccent,
      onImage: Colors.white,
      hero: const LinearGradient(
        colors: <Color>[Color(0xFFF7F6F3), Color(0xFFF7F6F3)],
      ),
      goldGradient: LinearGradient(colors: <Color>[accent, accent]),
      coolGradient: const LinearGradient(
        colors: <Color>[Color(0xFFF0EFEC), Color(0xFFF0EFEC)],
      ),
      posterFade: Palette._posterFade,
      softShadow: const <BoxShadow>[],
      goldShadow: const <BoxShadow>[],
      surfaceContainerLowest: const Color(0xFFFFFFFF),
      surfaceContainerLow: const Color(0xFFF7F6F3),
      surfaceContainer: const Color(0xFFF1F0ED),
      surfaceContainerHigh: const Color(0xFFEBEAE6),
      surfaceContainerHighest: const Color(0xFFE4E2DE),
      primaryContainer: accentSoft,
      onPrimaryContainer: const Color(0xFF1B1D21),
      secondaryContainer: const Color(0xFFE9E8E3),
      onSecondaryContainer: const Color(0xFF1B1D21),
      tertiaryContainer: const Color(0xFFF0E7DA),
      onTertiaryContainer: const Color(0xFF1B1D21),
      onSurfaceVariant: const Color(0xFF5F646D),
      outlineVariant: const Color(0x24000000),
    );
  }
  return Palette(
    isDark: true,
    bg: const Color(0xFF0D0F13),
    surface: const Color(0xFF15181E),
    surfaceHigh: const Color(0xFF1C2027),
    card: const Color(0xFF15181E),
    text: const Color(0xFFECEEF1),
    sub: const Color(0xFF9BA2AD),
    faint: const Color(0xFF6C737E),
    line: const Color(0x1FFFFFFF),
    danger: const Color(0xFFD97066),
    accent: accent,
    accentSoft: accentSoft,
    onAccent: onAccent,
    onImage: Colors.white,
    hero: const LinearGradient(
      colors: <Color>[Color(0xFF15181E), Color(0xFF15181E)],
    ),
    goldGradient: LinearGradient(colors: <Color>[accent, accent]),
    coolGradient: const LinearGradient(
      colors: <Color>[Color(0xFF1C2027), Color(0xFF1C2027)],
    ),
    posterFade: Palette._posterFade,
    softShadow: const <BoxShadow>[],
    goldShadow: const <BoxShadow>[],
    surfaceContainerLowest: const Color(0xFF0D0F13),
    surfaceContainerLow: const Color(0xFF171B21),
    surfaceContainer: const Color(0xFF1C2027),
    surfaceContainerHigh: const Color(0xFF242932),
    surfaceContainerHighest: const Color(0xFF2C313B),
    primaryContainer: Color.alphaBlend(
        accent.withOpacity(0.26), const Color(0xFF1C2027)),
    onPrimaryContainer: const Color(0xFFECEEF1),
    secondaryContainer: const Color(0xFF2A2F38),
    onSecondaryContainer: const Color(0xFFECEEF1),
    tertiaryContainer: const Color(0xFF332E28),
    onTertiaryContainer: const Color(0xFFECEEF1),
    onSurfaceVariant: const Color(0xFF9BA2AD),
    outlineVariant: const Color(0x24FFFFFF),
  );
}

/// 全局色板代理。
///
/// 用静态 getter 而不是 const 字段，是为了让全站 200+ 处 `Brand.xxx`
/// 在切换深浅/强调色后**立刻**读到新值，而不用把每个 widget 改成 context 取色。
/// 代价是这些值不再是编译期常量，UI 文件里的 `const TextStyle(color: ...)`
/// 要去掉 const（已批量处理）。
class Brand {
  static Palette _p = buildPalette(true, AccentPreset.crimson);

  static Palette get p => _p;

  static void apply(ThemeModePref mode, AccentPreset preset, Brightness platform) {
    final bool dark = mode == ThemeModePref.dark ||
        (mode == ThemeModePref.system && platform == Brightness.dark);
    _p = buildPalette(dark, preset);
  }

  static Color get bg => _p.bg;
  static Color get surface => _p.surface;
  static Color get surfaceHigh => _p.surfaceHigh;
  static Color get card => _p.card;
  static Color get text => _p.text;
  static Color get sub => _p.sub;
  static Color get faint => _p.faint;
  static Color get line => _p.line;
  static Color get danger => _p.danger;
  static Color get accent => _p.accent;
  static Color get accentSoft => _p.accentSoft;
  static Color get onAccent => _p.onAccent;
  static Color get onImage => _p.onImage;
  static Color get gold => _p.gold;
  static Color get goldDeep => _p.goldDeep;
  static Color get ink => _p.ink;
  static Color get blue => _p.blue;
  static LinearGradient get hero => _p.hero;
  static LinearGradient get goldGradient => _p.goldGradient;
  static LinearGradient get coolGradient => _p.coolGradient;
  static LinearGradient get posterFade => _p.posterFade;
  static List<BoxShadow> get softShadow => _p.softShadow;
  static List<BoxShadow> get goldShadow => _p.goldShadow;
  static bool get isDark => _p.isDark;
  // M3 tonal 层：组件和页面可直接取，深浅 / 强调色切换时同步变化。
  static Color get surfaceContainerLowest => _p.surfaceContainerLowest;
  static Color get surfaceContainerLow => _p.surfaceContainerLow;
  static Color get surfaceContainer => _p.surfaceContainer;
  static Color get surfaceContainerHigh => _p.surfaceContainerHigh;
  static Color get surfaceContainerHighest => _p.surfaceContainerHighest;
  static Color get primaryContainer => _p.primaryContainer;
  static Color get onPrimaryContainer => _p.onPrimaryContainer;
  static Color get secondaryContainer => _p.secondaryContainer;
  static Color get onSecondaryContainer => _p.onSecondaryContainer;
  static Color get tertiaryContainer => _p.tertiaryContainer;
  static Color get onTertiaryContainer => _p.onTertiaryContainer;
  static Color get onSurfaceVariant => _p.onSurfaceVariant;
  static Color get outlineVariant => _p.outlineVariant;
}

/// 外观状态：深浅模式 + 强调色，持久化到 SharedPreferences。
class ThemeState extends ChangeNotifier {
  ThemeModePref _mode = ThemeModePref.system;
  AccentPreset _accent = AccentPreset.crimson;
  Brightness _platform = Brightness.dark;

  ThemeModePref get mode => _mode;
  AccentPreset get accent => _accent;
  Brightness get platform => _platform;

  Future<void> load(Brightness platform) async {
    _platform = platform;
    final int mi = await AppPrefs.themeModeRaw();
    final int ai = await AppPrefs.accentRaw();
    _mode = (mi >= 0 && mi < ThemeModePref.values.length)
        ? ThemeModePref.values[mi]
        : ThemeModePref.system;
    _accent = (ai >= 0 && ai < AccentPreset.values.length)
        ? AccentPreset.values[ai]
        : AccentPreset.crimson;
    Brand.apply(_mode, _accent, _platform);
    notifyListeners();
  }

  void syncPlatform(Brightness b) {
    if (b == _platform) return;
    _platform = b;
    Brand.apply(_mode, _accent, _platform);
    notifyListeners();
  }

  Future<void> setMode(ThemeModePref m) async {
    _mode = m;
    await AppPrefs.setThemeModeRaw(m.index);
    Brand.apply(_mode, _accent, _platform);
    notifyListeners();
  }

  Future<void> setAccent(AccentPreset a) async {
    _accent = a;
    await AppPrefs.setAccentRaw(a.index);
    Brand.apply(_mode, _accent, _platform);
    notifyListeners();
  }
}

ThemeData buildBrandTheme() {
  final Palette p = Brand.p;
  final QxGlass glass = buildQxGlass();
  final ColorScheme scheme = (p.isDark ? ColorScheme.dark() : ColorScheme.light()).copyWith(
    primary: p.accent,
    onPrimary: p.onAccent,
    secondary: p.sub,
    onSecondary: p.text,
    surface: p.surface,
    onSurface: p.text,
    error: p.danger,
    onError: Colors.white,
    outline: glass.border,
    outlineVariant: p.outlineVariant,
    onSurfaceVariant: p.onSurfaceVariant,
    surfaceContainerLowest: p.surfaceContainerLowest,
    surfaceContainerLow: p.surfaceContainerLow,
    surfaceContainer: p.surfaceContainer,
    surfaceContainerHigh: p.surfaceContainerHigh,
    surfaceContainerHighest: p.surfaceContainerHighest,
    primaryContainer: p.primaryContainer,
    onPrimaryContainer: p.onPrimaryContainer,
    secondaryContainer: p.secondaryContainer,
    onSecondaryContainer: p.onSecondaryContainer,
    tertiaryContainer: p.tertiaryContainer,
    onTertiaryContainer: p.onTertiaryContainer,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: p.isDark ? Brightness.dark : Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.bg,
    canvasColor: p.bg,
    dividerColor: p.line,
    // 中性面板主题扩展：页面用 context.qx 读取实色 / 细线。
    // 用 ThemeExtension 而不是全局静态色，切深浅 / 强调色时能平滑过渡。
    extensions: <ThemeExtension<dynamic>>[glass],
    iconTheme: IconThemeData(color: p.sub, size: 20),
    appBarTheme: AppBarTheme(
      backgroundColor: p.bg,
      foregroundColor: p.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      iconTheme: IconThemeData(color: p.text),
      titleTextStyle: TextStyle(
          color: p.text,
          fontSize: UiTokens.t26,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3),
    ),
    textTheme: TextTheme(
      displaySmall: TextStyle(
          color: p.text, fontSize: UiTokens.t32, fontWeight: FontWeight.w700),
      headlineSmall: TextStyle(
          color: p.text, fontSize: UiTokens.t26, fontWeight: FontWeight.w700),
      titleLarge: TextStyle(
          color: p.text, fontSize: UiTokens.t20, fontWeight: FontWeight.w700),
      titleMedium: TextStyle(
          color: p.text, fontSize: UiTokens.t17, fontWeight: FontWeight.w700),
      titleSmall: TextStyle(
          color: p.text, fontSize: UiTokens.t14, fontWeight: FontWeight.w600),
      bodyLarge:
          TextStyle(color: p.text, fontSize: UiTokens.t15, height: 1.6),
      bodyMedium:
          TextStyle(color: p.text, fontSize: UiTokens.t14, height: 1.6),
      bodySmall:
          TextStyle(color: p.sub, fontSize: UiTokens.t12, height: 1.6),
      labelLarge: TextStyle(
          color: p.text,
          fontSize: UiTokens.t14,
          fontWeight: FontWeight.w600),
      labelMedium: TextStyle(
          color: p.sub,
          fontSize: UiTokens.t12,
          fontWeight: FontWeight.w500),
      labelSmall: TextStyle(color: p.faint, fontSize: UiTokens.t11),
    ),
    cardTheme: CardTheme(
      color: p.surfaceContainerLow,
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(UiTokens.rLg),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: p.surfaceContainerHigh,
      selectedColor: p.secondaryContainer,
      labelStyle: TextStyle(
          color: p.onSurfaceVariant, fontSize: UiTokens.t12),
      secondaryLabelStyle: TextStyle(
          color: p.onSecondaryContainer, fontSize: UiTokens.t12),
      side: BorderSide.none,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(UiTokens.rSm)),
      padding: const EdgeInsets.symmetric(
          horizontal: UiTokens.s3, vertical: 6),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: p.accent,
      inactiveTrackColor: glass.tintStrong,
      thumbColor: p.accent,
      overlayColor: p.accent.withOpacity(0.14),
      trackHeight: 3,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith<Color>((Set<WidgetState> s) =>
          s.contains(WidgetState.selected) ? p.accent : p.faint),
      trackColor: WidgetStateProperty.resolveWith<Color>((Set<WidgetState> s) =>
          s.contains(WidgetState.selected)
              ? p.accent.withOpacity(0.42)
              : glass.tintStrong),
    ),
    dialogTheme: DialogTheme(
      backgroundColor: p.surfaceContainerHigh,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(UiTokens.rXl),
      ),
      titleTextStyle: TextStyle(
          color: p.text, fontSize: UiTokens.t17, fontWeight: FontWeight.w600),
      contentTextStyle:
          TextStyle(color: p.sub, fontSize: UiTokens.t13, height: 1.6),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surfaceContainerLow,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
            top: Radius.circular(UiTokens.rLg)),
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: p.sub,
      textColor: p.text,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(UiTokens.rSm)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surfaceContainerHigh,
      hintStyle: TextStyle(color: p.faint, fontSize: UiTokens.t14),
      labelStyle: TextStyle(color: p.sub, fontSize: UiTokens.t14),
      contentPadding: const EdgeInsets.symmetric(
          horizontal: UiTokens.s4, vertical: UiTokens.s4),
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(UiTokens.rMd),
          borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(UiTokens.rMd),
          borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(UiTokens.rMd),
          borderSide: BorderSide(color: p.accent, width: 1.4)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.accent,
        foregroundColor: p.onAccent,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(UiTokens.rSm)),
        padding: const EdgeInsets.symmetric(
            vertical: UiTokens.s4, horizontal: UiTokens.s5),
        textStyle: TextStyle(
            fontSize: UiTokens.t14, fontWeight: FontWeight.w600),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.surfaceContainerHighest,
      contentTextStyle:
          TextStyle(color: p.text, fontSize: UiTokens.t13),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(UiTokens.rSm),
      ),
    ),
    dividerTheme:
        DividerThemeData(color: glass.hairline, thickness: 0.7, space: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.accent, linearTrackColor: p.surfaceContainerHighest),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: <TargetPlatform, PageTransitionsBuilder>{
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
      },
    ),
  );
}

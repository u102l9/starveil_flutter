import 'package:flutter/material.dart';
import 'core/config/app_prefs.dart';

/// 外观偏好。
enum ThemeModePref { system, light, dark }

/// 强调色预设：同一套中性色阶，换一个 accent 就是另一套气质。
enum AccentPreset {
  brass('黄铜', 0xFFB8912F),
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
        colors: <Color>[Color(0xFFEDEBE5), Color(0xFFF7F6F3)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      goldGradient: LinearGradient(colors: <Color>[accent, accent]),
      coolGradient: const LinearGradient(
        colors: <Color>[Color(0xFFE8E7E3), Color(0xFFF2F1ED)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      posterFade: Palette._posterFade,
      softShadow: const <BoxShadow>[
        BoxShadow(color: Color(0x0A000000), blurRadius: 8, offset: Offset(0, 2)),
      ],
      goldShadow: const <BoxShadow>[],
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
      colors: <Color>[Color(0xFF15181E), Color(0xFF101318)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
    goldGradient: LinearGradient(colors: <Color>[accent, accent]),
    coolGradient: const LinearGradient(
      colors: <Color>[Color(0xFF20242C), Color(0xFF171A20)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
    posterFade: Palette._posterFade,
    softShadow: const <BoxShadow>[
      BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4)),
    ],
    goldShadow: const <BoxShadow>[],
  );
}

/// 全局色板代理。
///
/// 用静态 getter 而不是 const 字段，是为了让全站 200+ 处 `Brand.xxx`
/// 在切换深浅/强调色后**立刻**读到新值，而不用把每个 widget 改成 context 取色。
/// 代价是这些值不再是编译期常量，UI 文件里的 `const TextStyle(color: ...)`
/// 要去掉 const（已批量处理）。
class Brand {
  static Palette _p = buildPalette(true, AccentPreset.brass);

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
}

/// 外观状态：深浅模式 + 强调色，持久化到 SharedPreferences。
class ThemeState extends ChangeNotifier {
  ThemeModePref _mode = ThemeModePref.system;
  AccentPreset _accent = AccentPreset.brass;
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
        : AccentPreset.brass;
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
  final ColorScheme scheme = (p.isDark ? ColorScheme.dark() : ColorScheme.light()).copyWith(
    primary: p.accent,
    onPrimary: p.onAccent,
    secondary: p.sub,
    onSecondary: p.text,
    surface: p.surface,
    onSurface: p.text,
    error: p.danger,
    onError: Colors.white,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: p.isDark ? Brightness.dark : Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.bg,
    canvasColor: p.bg,
    dividerColor: p.line,
    iconTheme: IconThemeData(color: p.sub, size: 20),
    appBarTheme: AppBarTheme(
      backgroundColor: p.bg,
      foregroundColor: p.text,
      elevation: 0,
      centerTitle: false,
      iconTheme: IconThemeData(color: p.text),
      titleTextStyle: TextStyle(
          color: p.text, fontSize: 17, fontWeight: FontWeight.w500),
    ),
    textTheme: TextTheme(
      bodyLarge: TextStyle(color: p.text, fontSize: 15, height: 1.6),
      bodyMedium: TextStyle(color: p.text, fontSize: 14, height: 1.6),
      bodySmall: TextStyle(color: p.sub, fontSize: 12, height: 1.6),
      titleMedium:
          TextStyle(color: p.text, fontSize: 16, fontWeight: FontWeight.w500),
      titleLarge:
          TextStyle(color: p.text, fontSize: 20, fontWeight: FontWeight.w500),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surfaceHigh,
      hintStyle: TextStyle(color: p.faint, fontSize: 14),
      labelStyle: TextStyle(color: p.sub, fontSize: 14),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: p.line)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: p.accent, width: 1.2)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.accent,
        foregroundColor: p.onAccent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.surfaceHigh,
      contentTextStyle: TextStyle(color: p.text, fontSize: 13),
      behavior: SnackBarBehavior.floating,
    ),
    dividerTheme: DividerThemeData(color: p.line, thickness: 0.7, space: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.accent, linearTrackColor: p.surfaceHigh),
  );
}

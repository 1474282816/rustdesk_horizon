import 'package:flutter/material.dart';

/// UU 配色（浅色 / 深色两套）。
///
/// 浅色取自 GameViewer 的 QSS；深色是按同一套语义推的，
/// 保证深色主题下 UU 布局和设置页不会出现白底黑字。
class UuPalette {
  final Color brand;
  final Color brandHover;
  final Color brandPressed;
  final Color brandLight;
  final Color brandBorder;

  final Color windowBg;
  final Color panel;
  final Color sidebarBg;
  final Color hoverBg;
  final Color selectedBg;

  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color textPlaceholder;

  final Color border;
  final Color borderLight;
  final Color divider;

  final Color success;
  final Color warning;
  final Color danger;
  final Color offline;

  const UuPalette({
    required this.brand,
    required this.brandHover,
    required this.brandPressed,
    required this.brandLight,
    required this.brandBorder,
    required this.windowBg,
    required this.panel,
    required this.sidebarBg,
    required this.hoverBg,
    required this.selectedBg,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.textPlaceholder,
    required this.border,
    required this.borderLight,
    required this.divider,
    required this.success,
    required this.warning,
    required this.danger,
    required this.offline,
  });

  static const light = UuPalette(
    brand: Color(0xFF3A7BFC),
    brandHover: Color(0xFF4891FF),
    brandPressed: Color(0xFF0066FF),
    brandLight: Color(0xFFE8F2FF),
    brandBorder: Color(0xFFB5D3FF),
    windowBg: Color(0xFFF9F9F9),
    panel: Color(0xFFFFFFFF),
    sidebarBg: Color(0xFFF7F8FA),
    hoverBg: Color(0xFFF2F3F5),
    selectedBg: Color(0xFFE8F2FF),
    textPrimary: Color(0xFF333333),
    textSecondary: Color(0xFF606266),
    textTertiary: Color(0xFF909399),
    textPlaceholder: Color(0xFFB0B3B8),
    border: Color(0xFFD9D9D9),
    borderLight: Color(0xFFEDEFF2),
    divider: Color(0xFFF2F3F5),
    success: Color(0xFF52C41A),
    warning: Color(0xFFFAAD14),
    danger: Color(0xFFE71023),
    offline: Color(0xFFB0B3B8),
  );

  static const dark = UuPalette(
    brand: Color(0xFF3A7BFC),
    brandHover: Color(0xFF5A93FF),
    brandPressed: Color(0xFF2D68E0),
    brandLight: Color(0xFF1E2C45),
    brandBorder: Color(0xFF2F4C7E),
    windowBg: Color(0xFF1B1C1F),
    panel: Color(0xFF242529),
    sidebarBg: Color(0xFF1F2024),
    hoverBg: Color(0xFF2C2E33),
    selectedBg: Color(0xFF1E2C45),
    textPrimary: Color(0xFFE6E6E6),
    textSecondary: Color(0xFFA8ABB2),
    textTertiary: Color(0xFF85898F),
    textPlaceholder: Color(0xFF6B6F76),
    border: Color(0xFF3A3C42),
    borderLight: Color(0xFF303237),
    divider: Color(0xFF2A2C31),
    success: Color(0xFF52C41A),
    warning: Color(0xFFFAAD14),
    danger: Color(0xFFE71023),
    offline: Color(0xFF6B6F76),
  );

  /// 按当前 Theme 的明暗取色
  static UuPalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

/// UU 远程（网易 GameViewer）视觉规范。
///
/// 色值/圆角/字号全部取自 `GameViewer.exe` 内嵌的 QSS 与主题表
/// （`@ThemeColor(k*)` token + `#RRGGBB` 常量），不是凭感觉调的：
///
/// ```
/// #3A7BFC  品牌蓝（主按钮/选中态）
/// #0066FF  强调蓝（链接/焦点）
/// #4891FF  品牌蓝 hover
/// #E8F2FF  浅蓝底（选中行/标签底）
/// #F9F9F9  窗口底色
/// #FFFFFF  卡片/面板
/// #333333  主文字
/// #606266  次要文字
/// #B0B3B8  占位/禁用文字
/// #D9D9D9  分割线/边框
/// #F2F3F5  浅分隔/悬停底
/// ```
///
/// 圆角：主容器 4px，弹层 7px，按钮 3px
/// 字体：Microsoft YaHei UI，正文 14px，辅助 12px
class UuTheme {
  UuTheme._();

  /// 当前主题下的配色
  static UuPalette of(BuildContext context) => UuPalette.of(context);

  // ---------------- 品牌色 ----------------
  static const Color brand = Color(0xFF3A7BFC);
  static const Color brandHover = Color(0xFF4891FF);
  static const Color brandPressed = Color(0xFF0066FF);
  static const Color brandLight = Color(0xFFE8F2FF);
  static const Color brandBorder = Color(0xFFB5D3FF);

  // ---------------- 背景 ----------------
  /// 窗口底色（UU 的 HomePageMainWindow 背景）
  static const Color windowBg = Color(0xFFF9F9F9);

  /// 面板/卡片
  static const Color panel = Color(0xFFFFFFFF);

  /// 侧边栏底色（比窗口底色略深一点，UU 用的 kFillGray249）
  static const Color sidebarBg = Color(0xFFF7F8FA);

  /// 悬停态背景
  static const Color hoverBg = Color(0xFFF2F3F5);

  /// 选中态背景（浅蓝）
  static const Color selectedBg = Color(0xFFE8F2FF);

  // ---------------- 文字 ----------------
  static const Color textPrimary = Color(0xFF333333);
  static const Color textSecondary = Color(0xFF606266);
  static const Color textTertiary = Color(0xFF909399);
  static const Color textPlaceholder = Color(0xFFB0B3B8);
  static const Color textOnBrand = Color(0xFFFFFFFF);

  // ---------------- 边框 ----------------
  static const Color border = Color(0xFFD9D9D9);
  static const Color borderLight = Color(0xFFEDEFF2);
  static const Color divider = Color(0xFFF2F3F5);

  // ---------------- 语义色 ----------------
  static const Color success = Color(0xFF52C41A);
  static const Color warning = Color(0xFFFAAD14);
  static const Color danger = Color(0xFFE71023);
  static const Color offline = Color(0xFFB0B3B8);

  // ---------------- 圆角 ----------------
  static const double radiusContainer = 4;
  static const double radiusPopover = 7;
  static const double radiusButton = 3;
  /// 卡片圆角。CrossDesk 用的是大圆角卡片（14~18），
  /// 比原先 4px 的「工具软件」观感更现代，设置页统一走这个值。
  static const double radiusCard = 14;
  /// 弹层/整页 sheet（设备墙详情、诊断面板）用更大的圆角。
  static const double radiusSheet = 18;
  /// 分段控件、胶囊按钮。
  static const double radiusPill = 10;

  static BorderRadius get borderRadiusContainer =>
      BorderRadius.circular(radiusContainer);
  static BorderRadius get borderRadiusPopover =>
      BorderRadius.circular(radiusPopover);
  static BorderRadius get borderRadiusButton =>
      BorderRadius.circular(radiusButton);
  static BorderRadius get borderRadiusCard =>
      BorderRadius.circular(radiusCard);
  static BorderRadius get borderRadiusSheet =>
      BorderRadius.circular(radiusSheet);
  static BorderRadius get borderRadiusPill =>
      BorderRadius.circular(radiusPill);

  // ---------------- 间距 ----------------
  static const double spaceXs = 4;
  static const double spaceSm = 8;
  static const double spaceMd = 12;
  static const double spaceLg = 16;
  static const double spaceXl = 24;
  static const double space2xl = 32;

  // ---------------- 控件尺寸 ----------------
  /// 工具栏按钮（UU 的浮动条按钮约 32x32）
  static const double toolbarButton = 32;
  static const double toolbarHeight = 44;
  static const double sidebarWidth = 200;

  // ---------------- 字体 ----------------
  static const String fontFamily = 'Microsoft YaHei UI';
  static const double fontBody = 14;
  static const double fontCaption = 12;
  static const double fontTitle = 16;
  /// 卡片/分组标题。CrossDesk 的分组标题比正文大一档、加粗、不抢戏。
  static const double fontSectionTitle = 15;
  /// 页面大标题（设备墙、诊断面板顶部）。
  static const double fontPageTitle = 22;

  static TextStyle get body =>
      const TextStyle(fontSize: fontBody, color: textPrimary);
  static TextStyle get caption =>
      const TextStyle(fontSize: fontCaption, color: textSecondary);
  static TextStyle get title => const TextStyle(
      fontSize: fontTitle, color: textPrimary, fontWeight: FontWeight.w600);

  static TextStyle sectionTitle(Color color) => TextStyle(
        fontSize: fontSectionTitle,
        color: color,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
      );

  // ---------------- 阴影 ----------------
  /// 弹层阴影（UU:kShadowBlackAlpha26）
  static List<BoxShadow> get popoverShadow => [
        BoxShadow(
          color: Colors.black.withOpacity(0.10),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
      ];

  /// 浮动工具栏阴影
  static List<BoxShadow> get toolbarShadow => [
        BoxShadow(
          color: Colors.black.withOpacity(0.12),
          blurRadius: 10,
          offset: const Offset(0, 2),
        ),
      ];

  /// 把 UU 配色套到 Material ThemeData 上。
  /// 这样已有页面不用逐个改，先整体换肤，再逐步精修布局。
  static ThemeData applyTo(ThemeData base, {bool dark = false}) {
    final p = dark ? UuPalette.dark : UuPalette.light;
    // 用局部变量遮蔽同名静态成员，下面整段配色自动跟随明暗
    final brand = p.brand;
    final textOnBrand = Colors.white;
    final panel = p.panel;
    final windowBg = p.windowBg;
    final textPrimary = p.textPrimary;
    final textPlaceholder = p.textPlaceholder;
    final border = p.border;
    final borderLight = p.borderLight;
    final divider = p.divider;
    final danger = p.danger;
    final body = TextStyle(fontSize: fontBody, color: p.textPrimary);
    final scheme = ColorScheme.fromSeed(
      seedColor: brand,
      brightness: dark ? Brightness.dark : Brightness.light,
    ).copyWith(
      primary: brand,
      onPrimary: textOnBrand,
      secondary: brand,
      surface: panel,
      onSurface: textPrimary,
      error: danger,
      outline: border,
      outlineVariant: borderLight,
    );
    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: windowBg,
      canvasColor: panel,
      dividerColor: border,
      textTheme: base.textTheme.apply(
        fontFamily: fontFamily,
        bodyColor: textPrimary,
        displayColor: textPrimary,
      ),
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: panel,
        foregroundColor: textPrimary,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: base.cardTheme.copyWith(
        color: panel,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: borderRadiusContainer,
          side: BorderSide(color: borderLight),
        ),
      ),
      dividerTheme: DividerThemeData(color: divider, thickness: 1, space: 1),
      // 对话框（改名、删除确认、设密码等）跟着主题走，避免深色下白底黑字
      dialogTheme: base.dialogTheme.copyWith(
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusPopover),
        ),
        titleTextStyle: TextStyle(
          fontSize: fontTitle,
          color: textPrimary,
          fontWeight: FontWeight.w600,
        ),
        contentTextStyle: TextStyle(fontSize: fontBody, color: textPrimary),
      ),
      popupMenuTheme: base.popupMenuTheme.copyWith(
        color: panel,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: borderRadiusPopover),
        textStyle: body,
        elevation: 6,
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: MaterialStatePropertyAll(panel),
          surfaceTintColor: const MaterialStatePropertyAll(Colors.transparent),
        ),
      ),
      menuBarTheme: MenuBarThemeData(
        style: MenuStyle(
          backgroundColor: MaterialStatePropertyAll(panel),
        ),
      ),
      tooltipTheme: base.tooltipTheme.copyWith(
        decoration: BoxDecoration(
          color: const Color(0xE6333333),
          borderRadius: BorderRadius.circular(4),
        ),
        textStyle: const TextStyle(color: Colors.white, fontSize: fontCaption),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: brand,
          foregroundColor: textOnBrand,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: borderRadiusButton),
          padding:
              const EdgeInsets.symmetric(horizontal: spaceLg, vertical: 9),
          textStyle: const TextStyle(fontSize: fontBody),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: brand,
          shape: RoundedRectangleBorder(borderRadius: borderRadiusButton),
          textStyle: const TextStyle(fontSize: fontBody),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary,
          side: BorderSide(color: border),
          shape: RoundedRectangleBorder(borderRadius: borderRadiusButton),
          textStyle: const TextStyle(fontSize: fontBody),
        ),
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        isDense: true,
        filled: true,
        fillColor: dark ? const Color(0xFF2B2D31) : const Color(0xFFFAFBFC),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: spaceMd, vertical: 9),
        hintStyle: TextStyle(color: textPlaceholder, fontSize: fontBody),
        border: OutlineInputBorder(
          borderRadius: borderRadiusContainer,
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: borderRadiusContainer,
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: borderRadiusContainer,
          borderSide: BorderSide(color: brand, width: 1),
        ),
      ),
      sliderTheme: base.sliderTheme.copyWith(
        activeTrackColor: brand,
        inactiveTrackColor: borderLight,
        thumbColor: Colors.white,
        overlayColor: brand.withOpacity(0.12),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: MaterialStateProperty.resolveWith(
          (s) => s.contains(MaterialState.selected) ? Colors.white : Colors.white,
        ),
        trackColor: MaterialStateProperty.resolveWith(
          (s) => s.contains(MaterialState.selected) ? brand : border,
        ),
        trackOutlineColor: MaterialStatePropertyAll(Colors.transparent),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: MaterialStateProperty.resolveWith(
          (s) => s.contains(MaterialState.selected) ? brand : Colors.transparent,
        ),
        checkColor: const MaterialStatePropertyAll(Colors.white),
        side: BorderSide(color: border, width: 1.2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(2)),
      ),
      radioTheme: RadioThemeData(
        fillColor: MaterialStateProperty.resolveWith(
          (s) => s.contains(MaterialState.selected) ? brand : border,
        ),
      ),
      scrollbarTheme: base.scrollbarTheme.copyWith(
        thumbColor: MaterialStatePropertyAll(textPrimary.withOpacity(0.18)),
        radius: const Radius.circular(4),
        thickness: const MaterialStatePropertyAll(6),
      ),
    );
  }
}

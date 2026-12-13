import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// UU 远程 Android 端的配色与基础控件。
///
/// 颜色值取自 UU 远程 4.51.0 的 `res/values/colors.xml`：
/// 主色 #3A7BFC，深主色 #0B66DD，深色背景 #111114 / #16161A / #1C1C20，
/// 深色描边 #28282F，浅色背景 #F0F4F7。
class UuMobileColors {
  UuMobileColors._();

  static const primary = Color(0xFF3A7BFC);
  static const primaryDark = Color(0xFF0B66DD);
  static const primaryDeep = Color(0xFF275BD6);
  static const primaryTint = Color(0x1F3A7BFC);

  static const lightBg = Color(0xFFF0F4F7);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightBorder = Color(0xFFE9ECF1);
  static const lightText = Color(0xFF040B18);
  static const lightTextSecondary = Color(0xFF626269);
  static const lightTextMuted = Color(0xFF8A8D91);

  static const darkBg = Color(0xFF111114);
  static const darkSurface = Color(0xFF1C1C20);
  static const darkSurface2 = Color(0xFF16161A);
  static const darkBorder = Color(0xFF28282F);
  static const darkText = Color(0xE0FFFFFF);
  static const darkTextSecondary = Color(0xA8FFFFFF);
  static const darkTextMuted = Color(0x70FFFFFF);

  static const success = Color(0xFF00E569);
  static const warning = Color(0xFFF57C2C);
  static const danger = Color(0xFFFA4B5A);

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color bg(BuildContext context) =>
      isDark(context) ? darkBg : lightBg;
  static Color surface(BuildContext context) =>
      isDark(context) ? darkSurface : lightSurface;
  static Color surface2(BuildContext context) =>
      isDark(context) ? darkSurface2 : const Color(0xFFF8FBFD);
  static Color border(BuildContext context) =>
      isDark(context) ? darkBorder : lightBorder;
  static Color text(BuildContext context) =>
      isDark(context) ? darkText : lightText;
  static Color textSecondary(BuildContext context) =>
      isDark(context) ? darkTextSecondary : lightTextSecondary;
  static Color textMuted(BuildContext context) =>
      isDark(context) ? darkTextMuted : lightTextMuted;
}

/// 把 UU 的配色套到现有 Material Theme 上，页面不用逐个改颜色。
class UuMobileTheme {
  UuMobileTheme._();

  static ThemeData applyTo(ThemeData base, {required bool dark}) {
    final bg =
        dark ? UuMobileColors.darkBg : UuMobileColors.lightBg;
    final surface =
        dark ? UuMobileColors.darkSurface : UuMobileColors.lightSurface;
    final border =
        dark ? UuMobileColors.darkBorder : UuMobileColors.lightBorder;
    final text = dark ? UuMobileColors.darkText : UuMobileColors.lightText;
    final secondary = dark
        ? UuMobileColors.darkTextSecondary
        : UuMobileColors.lightTextSecondary;
    final muted = dark
        ? UuMobileColors.darkTextMuted
        : UuMobileColors.lightTextMuted;

    final scheme = ColorScheme.fromSeed(
      seedColor: UuMobileColors.primary,
      brightness: dark ? Brightness.dark : Brightness.light,
    ).copyWith(
      primary: UuMobileColors.primary,
      onPrimary: Colors.white,
      secondary: UuMobileColors.primary,
      surface: surface,
      onSurface: text,
      error: UuMobileColors.danger,
    );

    return base.copyWith(
      brightness: dark ? Brightness.dark : Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      cardColor: surface,
      dividerColor: border,
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: text,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: bg,
          statusBarIconBrightness:
              dark ? Brightness.light : Brightness.dark,
          statusBarBrightness: dark ? Brightness.dark : Brightness.light,
          systemNavigationBarColor: surface,
          systemNavigationBarIconBrightness:
              dark ? Brightness.light : Brightness.dark,
        ),
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 8,
        titleTextStyle: TextStyle(
          color: text,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: UuPredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      dialogTheme: DialogTheme(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
        titleTextStyle: TextStyle(
          color: text,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
        contentTextStyle: TextStyle(color: secondary, fontSize: 14),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        textStyle: TextStyle(color: text, fontSize: 14),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: UuMobileColors.primary,
        textColor: text,
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1),
      iconTheme: IconThemeData(color: text),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: surface,
        selectedItemColor: UuMobileColors.primary,
        unselectedItemColor: muted,
        selectedLabelStyle:
            const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
        unselectedLabelStyle: const TextStyle(fontSize: 11),
        type: BottomNavigationBarType.fixed,
      ),
      textTheme: base.textTheme
          .apply(bodyColor: text, displayColor: text)
          .copyWith(
            bodyMedium: TextStyle(color: text, fontSize: 14),
            bodySmall: TextStyle(color: secondary, fontSize: 12),
          ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor:
            dark ? UuMobileColors.darkSurface2 : const Color(0xFFF8FBFD),
        hintStyle: TextStyle(color: muted, fontSize: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: UuMobileColors.primary),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: UuMobileColors.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(48),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          textStyle: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: dark ? UuMobileColors.darkSurface : text,
        contentTextStyle: TextStyle(
          color: dark ? UuMobileColors.darkText : Colors.white,
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

/// 手机端列表的过度滚动效果改成轻微拉伸，不再用主题蓝的发光效果。
class UuScrollBehavior extends MaterialScrollBehavior {
  const UuScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return StretchingOverscrollIndicator(
      axisDirection: details.direction,
      child: child,
    );
  }
}

class UuMobileCard extends StatelessWidget {
  const UuMobileCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: UuMobileColors.surface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: UuMobileColors.border(context)),
      ),
      child: child,
    );
  }
}

class UuPrimaryButton extends StatelessWidget {
  const UuPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.height = 48,
    this.radius,
    this.muted = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double height;
  final double? radius;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: muted
                ? const [Color(0xFFB7CEF8), Color(0xFFB7CEF8)]
                : enabled
                    ? const [
                        UuMobileColors.primary,
                        UuMobileColors.primaryDark
                      ]
                    : const [Color(0xFF3A3F4B), Color(0xFF2A2E38)],
          ),
          borderRadius: BorderRadius.circular(radius ?? height / 2),
          boxShadow: enabled && !muted
              ? [
                  BoxShadow(
                    color: UuMobileColors.primary.withOpacity(0.24),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ]
              : const [],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(radius ?? height / 2),
            onTap: onPressed,
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 20, color: Colors.white),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class UuSectionTitle extends StatelessWidget {
  const UuSectionTitle(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: TextStyle(
            color: UuMobileColors.text(context),
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const Spacer(),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// 安卓预测性返回转场（自实现）。
///
/// 手势进行中：本页缩小、右移、加圆角，下面直接露出上一页；
/// 松手取消则回到原位，松手确认则整页继续右滑并消失。
///
/// 不用框架自带的 PredictiveBackPageTransitionsBuilder：
/// 当前 Flutter 版本上它在本项目里会把本页整页画没，
/// 只剩上一页 + 左边缘一点阴影（实测录屏确认）。
class UuPredictiveBackPageTransitionsBuilder extends PageTransitionsBuilder {
  const UuPredictiveBackPageTransitionsBuilder();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 280);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // 手势事件必须由这里接管，否则路由动画不会被手指驱动
    return _UuBackGestureDetector(
      route: route,
      child: _UuCardPageTransition(animation: animation, child: child),
    );
  }
}

/// 把 Android 的预测性返回手势事件转发给当前路由，驱动它的 animation。
///
/// 框架里这段逻辑藏在私有的 _PredictiveBackGestureDetector 里，
/// 换掉 builder 就得自己写一份，否则手指拖动时动画完全不动。
class _UuBackGestureDetector extends StatefulWidget {
  const _UuBackGestureDetector({required this.route, required this.child});

  final PageRoute<dynamic> route;
  final Widget child;

  @override
  State<_UuBackGestureDetector> createState() => _UuBackGestureDetectorState();
}

class _UuBackGestureDetectorState extends State<_UuBackGestureDetector>
    with WidgetsBindingObserver {
  bool get _isEnabled =>
      widget.route.isCurrent && widget.route.popGestureEnabled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (backEvent.isButtonEvent || !_isEnabled) {
      return false;
    }
    widget.route.handleStartBackGesture(progress: 1 - backEvent.progress);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    widget.route.handleUpdateBackGestureProgress(
      progress: 1 - backEvent.progress,
    );
  }

  @override
  void handleCancelBackGesture() {
    widget.route.handleCancelBackGesture();
  }

  @override
  void handleCommitBackGesture() {
    widget.route.handleCommitBackGesture();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _UuCardPageTransition extends StatelessWidget {
  const _UuCardPageTransition({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        // t: 0 = 页面完整显示；1 = 手势拉到最深
        final t = (1.0 - animation.value).clamp(0.0, 1.0);
        if (t <= 0.001) return child!;
        final width = MediaQuery.sizeOf(context).width;
        return Transform.translate(
          offset: Offset(width * 0.18 * t, 0),
          child: Transform.scale(
            scale: 1.0 - 0.09 * t,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20 * t),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

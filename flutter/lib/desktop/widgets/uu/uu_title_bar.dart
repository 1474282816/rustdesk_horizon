import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/uu_theme.dart';
import 'package:flutter_hbb/desktop/widgets/uu/uu_i18n.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:get/get.dart';
import 'package:window_manager/window_manager.dart';

/// UU 风格标题栏（48px）。
///
/// 左边品牌区，右边复用 RustDesk 原本的窗口按钮（最小化/最大化/关闭），
/// 中间空白区负责拖动窗口和双击最大化，行为和原 tabbar 保持一致。
class UuTitleBar extends StatelessWidget {
  final DesktopTabController controller;
  final Widget? tail;

  const UuTitleBar({Key? key, required this.controller, this.tail})
      : super(key: key);

  static const double height = 48;

  @override
  Widget build(BuildContext context) {
    final p = UuPalette.of(context);
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: p.panel,
        border: Border(bottom: BorderSide(color: p.borderLight)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 16),
          loadIcon(20),
          const SizedBox(width: 8),
          Text(
            // 自定义客户端会改应用名，标题栏跟着走
            bind.mainGetAppNameSync(),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(width: 10),
          Container(width: 1, height: 14, color: p.borderLight),
          const SizedBox(width: 10),
          Text(
            uuT('Remote Control', '远程控制'),
            style: TextStyle(fontSize: 12, color: p.textTertiary),
          ),
          // 中间空白：拖动窗口 / 双击最大化
          const Expanded(child: _UuDragArea()),
          // 设置按钮仍是上游的 ActionIcon（InkWell）。它需要一个自己的
          // Material 才能画出悬浮底色，否则会被标题栏不透明底色盖住。
          if (tail != null)
            Material(type: MaterialType.transparency, child: tail!),
          const _UuWindowButtons(),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

/// 最小化 / 最大化 / 关闭
class _UuWindowButtons extends StatelessWidget {
  const _UuWindowButtons();

  @override
  Widget build(BuildContext context) {
    if (isMacOS) return const SizedBox();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _UuWindowButton(
          message: 'Minimize',
          icon: IconFont.min,
          onTap: () => windowManager.minimize(),
        ),
        Obx(() => _UuWindowButton(
              message:
                  stateGlobal.isMaximized.isTrue ? 'Restore' : 'Maximize',
              icon: stateGlobal.isMaximized.isTrue
                  ? IconFont.restore
                  : IconFont.max,
              onTap: () => toggleMaximize(true)
                  .then((v) => stateGlobal.setMaximized(v)),
            )),
        _UuWindowButton(
          message: 'Close',
          icon: IconFont.close,
          // 交给 window_manager 走原有关闭流程（DesktopTab 里会处理
          // “隐藏到托盘”还是退出，安装版和绿色版行为不同）
          onTap: () => windowManager.close(),
          isClose: true,
        ),
      ],
    );
  }
}

/// 单个窗口按钮，自己画悬浮底色。
///
/// 为什么不用 ActionIcon（InkWell + hoverColor）：InkWell 的水波纹和悬浮色
/// 是画在最近的 Material 上的，而 Material 在标题栏 Container 之上、
/// Container 的不透明底色又盖在 Material 的 ink 层上面，
/// 结果就是悬浮色被背景挡掉，鼠标移上去毫无反馈。
/// 这里直接用 MouseRegion + AnimatedContainer 自己画，跟 Material 无关，
/// 也方便对齐 Windows 原生的观感：普通按钮浅灰，关闭按钮红色。
class _UuWindowButton extends StatefulWidget {
  final String message;
  final IconData icon;
  final VoidCallback onTap;
  final bool isClose;

  const _UuWindowButton({
    required this.message,
    required this.icon,
    required this.onTap,
    this.isClose = false,
  });

  @override
  State<_UuWindowButton> createState() => _UuWindowButtonState();
}

class _UuWindowButtonState extends State<_UuWindowButton> {
  bool _hovering = false;
  bool _pressing = false;

  /// Windows 原生：最小化/最大化悬浮是浅灰（深色主题下用半透明白），
  /// 关闭按钮悬浮是 #C42B1C、按下更深一档。
  Color? _bg(UuPalette p, bool dark) {
    if (widget.isClose) {
      if (_pressing) return const Color(0xFFC50F1F);
      if (_hovering) return const Color(0xFFC42B1C);
      return null;
    }
    if (_pressing) {
      return dark ? const Color(0x33FFFFFF) : const Color(0x22000000);
    }
    if (_hovering) {
      return dark ? const Color(0x1AFFFFFF) : const Color(0x11000000);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final p = UuPalette.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    // 关闭按钮悬浮时图标转白，其余保持常规图标色
    final iconColor = widget.isClose && (_hovering || _pressing)
        ? Colors.white
        : p.textSecondary;
    return Tooltip(
      message: translate(widget.message),
      waitDuration: const Duration(seconds: 1),
      child: MouseRegion(
        cursor: SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() {
          _hovering = false;
          _pressing = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _pressing = true),
          onTapCancel: () => setState(() => _pressing = false),
          onTapUp: (_) => setState(() => _pressing = false),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            width: 46,
            height: UuTitleBar.height,
            color: _bg(p, dark),
            alignment: Alignment.center,
            child: Icon(widget.icon, size: 12, color: iconColor),
          ),
        ),
      ),
    );
  }
}

/// 标题栏空白区的拖拽/双击最大化（复刻 tabbar 的原有行为）。
class _UuDragArea extends StatefulWidget {
  const _UuDragArea();

  @override
  State<_UuDragArea> createState() => _UuDragAreaState();
}

class _UuDragAreaState extends State<_UuDragArea> {
  int _lastClickTime = 0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => startDragging(true),
      onTap: bind.isIncomingOnly() && isInHomePage()
          ? null
          : () {
              final now = DateTime.now().millisecondsSinceEpoch;
              if (now - _lastClickTime < bind.getDoubleClickTime()) {
                toggleMaximize(true)
                    .then((v) => stateGlobal.setMaximized(v));
              }
              _lastClickTime = now;
            },
    );
  }
}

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
          if (tail != null) tail!,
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
        ActionIcon(
          message: 'Minimize',
          icon: IconFont.min,
          isClose: false,
          onTap: () => windowManager.minimize(),
        ),
        Obx(() => ActionIcon(
              message:
                  stateGlobal.isMaximized.isTrue ? 'Restore' : 'Maximize',
              icon: stateGlobal.isMaximized.isTrue
                  ? IconFont.restore
                  : IconFont.max,
              isClose: false,
              boxSize: 32,
              onTap: () => toggleMaximize(true)
                  .then((v) => stateGlobal.setMaximized(v)),
            )),
        ActionIcon(
          message: 'Close',
          icon: IconFont.close,
          isClose: true,
          // 交给 window_manager 走原有关闭流程（DesktopTab 里会处理
          // “隐藏到托盘”还是退出，安装版和绿色版行为不同）
          onTap: () => windowManager.close(),
        ),
      ],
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

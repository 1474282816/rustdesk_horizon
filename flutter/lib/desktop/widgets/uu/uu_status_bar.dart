import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/uu_theme.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:get/get.dart';

/// 侧栏底部的服务状态条。
///
/// 旧首页底部有一行「服务未运行 / 启动服务」，UU 布局把它丢了，
/// 用户就看不到服务是否就绪，也没法一键拉起。这里按原逻辑重建：
/// 状态点颜色和文案跟 `connection_page.dart` 的 `OnlineStatusWidget` 一致，
/// 数据源同样是 `stateGlobal.svcStatus` + `bind.mainGetConnectStatus()`。
class UuStatusBar extends StatefulWidget {
  const UuStatusBar({Key? key}) : super(key: key);

  @override
  State<UuStatusBar> createState() => _UuStatusBarState();
}

class _UuStatusBarState extends State<UuStatusBar> {
  Timer? _timer;

  /// 服务被手动停掉（本地选项 stop-service）
  final _svcStopped = false.obs;

  @override
  void initState() {
    super.initState();
    // stop-service 这个 RxBool 由首页宿主注册，注册前 Get.find 会抛
    _svcStopped.value = _readStopped();
    _timer = periodic_immediate(const Duration(seconds: 1), _tick);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool _readStopped() {
    if (Get.isRegistered<RxBool>(tag: 'stop-service')) {
      return Get.find<RxBool>(tag: 'stop-service').value;
    }
    return false;
  }

  Future<void> _tick() async {
    if (!mounted) return;
    try {
      final status =
          jsonDecode(await bind.mainGetConnectStatus()) as Map<String, dynamic>;
      final num = status['status_num'] as int;
      stateGlobal.svcStatus.value = num == 0
          ? SvcStatus.connecting
          : (num == 1 ? SvcStatus.ready : SvcStatus.notReady);
    } catch (_) {
      // 读不到就保持上一次的状态，不打断界面
    }
    final stopped = _readStopped();
    if (stopped != _svcStopped.value) {
      _svcStopped.value = stopped;
    }
  }

  String get _text {
    if (_svcStopped.value) return translate('Service is not running');
    switch (stateGlobal.svcStatus.value) {
      case SvcStatus.connecting:
        return translate('connecting_status');
      case SvcStatus.notReady:
        return translate('not_ready_status');
      case SvcStatus.ready:
        return translate('Ready');
    }
  }

  Color _dotColor(UuPalette p) {
    if (_svcStopped.value) return p.warning;
    switch (stateGlobal.svcStatus.value) {
      case SvcStatus.ready:
        return p.success;
      case SvcStatus.connecting:
        return p.warning;
      case SvcStatus.notReady:
        return p.danger;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = UuPalette.of(context);
    // 仅出站客户端不需要服务状态（旧首页同样不显示 OnlineStatusWidget）
    if (bind.isOutgoingOnly()) return const SizedBox.shrink();
    return Obx(() => Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 12, 0),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _dotColor(p),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Tooltip(
                  message: _text,
                  child: Text(
                    _text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: UuTheme.fontCaption,
                      color: p.textSecondary,
                    ),
                  ),
                ),
              ),
              if (_svcStopped.value)
                InkWell(
                  borderRadius: BorderRadius.circular(3),
                  onTap: () => start_service(true),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Text(
                      translate('Start service'),
                      style: TextStyle(
                        fontSize: UuTheme.fontCaption,
                        color: p.brand,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ));
  }
}

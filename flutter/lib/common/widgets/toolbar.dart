import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart';
import 'package:flutter_hbb/common/widgets/login.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/widgets/remote_toolbar.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:get/get.dart';

// ── Virtual Display resolution presets ──────────────────────────────────────

class VdResolutionPreset {
  final String label;
  final int width;
  final int height;
  final String category;
  const VdResolutionPreset(this.label, this.width, this.height, this.category);
  String get resolution => '${width}x$height';
}

const String kVdResolutionAuto = 'auto';

const List<VdResolutionPreset> kVdResolutionPresets = [
  // Monitors
  VdResolutionPreset('4K UHD', 3840, 2160, 'Monitor'),
  VdResolutionPreset('QHD (1440p)', 2560, 1440, 'Monitor'),
  VdResolutionPreset('Full HD (1080p)', 1920, 1080, 'Monitor'),
  VdResolutionPreset('WUXGA', 1920, 1200, 'Monitor'),
  VdResolutionPreset('HD (720p)', 1280, 720, 'Monitor'),
  // Tablets
  VdResolutionPreset('iPad Pro 12.9"', 2732, 2048, 'Tablet'),
  VdResolutionPreset('iPad Pro 11"', 2388, 1668, 'Tablet'),
  VdResolutionPreset('iPad Air / iPad 10', 2360, 1640, 'Tablet'),
  VdResolutionPreset('iPad Mini 6', 2266, 1488, 'Tablet'),
  VdResolutionPreset('Galaxy Tab S9 Ultra', 2800, 1752, 'Tablet'),
  VdResolutionPreset('Galaxy Tab S9+', 2560, 1600, 'Tablet'),
  // UltraWide
  VdResolutionPreset('UltraWide QHD', 3440, 1440, 'UltraWide'),
];

/// Per-peer selected VD resolution (transient, not persisted).
final Map<String, String> _vdSelectedResolution = {};

String _getVdResolution(String peerId) =>
    _vdSelectedResolution[peerId] ?? kVdResolutionAuto;

void _setVdResolution(String peerId, String resolution) {
  _vdSelectedResolution[peerId] = resolution;
}

bool _isWindowsMode1PrivacyImpl(String privacyModeImpl) {
  return privacyModeImpl == kPrivacyModeImplMag ||
      privacyModeImpl == kPrivacyModeImplExcludeFromCapture;
}

// macOS 隐私模式会黑掉所有在线显示器；Windows 模式 1 用遮罩窗口盖住本机全部屏幕，
// 所以远端切换显示器不会削弱本地隐私保护。这段和采集后端能力无关，单独判断。
// 旧版 Windows 放大镜采集器在多显示器下不可靠，WebRTC 的
// screen_capturer_win_magnifier 在 SM_CMONITORS != 1 时也会自己关掉。
bool allowDisplaySwitchInPrivacyMode(PeerInfo pi, String privacyModeImpl) {
  return pi.platform == kPeerPlatformMacOS ||
      (pi.platform == kPeerPlatformWindows &&
          _isWindowsMode1PrivacyImpl(privacyModeImpl) &&
          versionCmp(pi.version, '1.4.8') >= 0);
}

/// 取客户端主显示器的物理像素分辨率（不受系统缩放影响）。
/// 超级屏要的是 1:1 超采样，所以不能用逻辑分辨率；
/// 拿不到时返回空串，服务端会退回默认 1920x1080。
String clientPrimaryResolution() {
  try {
    // 优先取当前窗口所在显示器（多屏时窗口在副屏也能对上）
    final viewDisplay = ui.PlatformDispatcher.instance.implicitView?.display;
    if (viewDisplay != null) {
      final w = viewDisplay.size.width.round();
      final h = viewDisplay.size.height.round();
      if (w > 0 && h > 0) return '${w}x$h';
    }
  } catch (_) {}
  try {
    final displays = ui.PlatformDispatcher.instance.displays;
    if (displays.isNotEmpty) {
      final size = displays.first.size;
      final w = size.width.round();
      final h = size.height.round();
      if (w > 0 && h > 0) return '${w}x$h';
    }
  } catch (_) {}
  try {
    final size = ui.PlatformDispatcher.instance.views.first.physicalSize;
    final w = size.width.round();
    final h = size.height.round();
    if (w > 0 && h > 0) return '${w}x$h';
  } catch (_) {}
  return '';
}

// ── Resolution picker widget ────────────────────────────────────────────────

Widget _buildVdResolutionPicker({
  required FFI ffi,
  required String id,
  VoidCallback? clickCallBack,
}) {
  final currentRes = _getVdResolution(id);
  final currentLabel = currentRes == kVdResolutionAuto
      ? translate('Auto')
      : kVdResolutionPresets
                .where((p) => p.resolution == currentRes)
                .map((p) => '${p.label} (${p.resolution})')
                .firstOrNull ??
            currentRes;

  if (isDesktop || isWebDesktop) {
    return _buildVdResolutionSubmenuDesktop(
      id: id,
      currentRes: currentRes,
      currentLabel: currentLabel,
      clickCallBack: clickCallBack,
    );
  } else {
    return _buildVdResolutionExpansionMobile(
      id: id,
      currentRes: currentRes,
      currentLabel: currentLabel,
      clickCallBack: clickCallBack,
    );
  }
}

Widget _buildVdResolutionSubmenuDesktop({
  required String id,
  required String currentRes,
  required String currentLabel,
  VoidCallback? clickCallBack,
}) {
  final items = <Widget>[];

  // "Auto" option
  items.add(RadioMenuButton<String>(
    value: kVdResolutionAuto,
    groupValue: currentRes,
    closeOnActivate: true,
    onChanged: (val) {
      if (val != null) _setVdResolution(id, val);
      clickCallBack?.call();
    },
    child: Text(translate('Auto')),
  ));

  // Preset groups
  String? lastCat;
  for (final p in kVdResolutionPresets) {
    if (p.category != lastCat) {
      items.add(const Divider());
      lastCat = p.category;
    }
    items.add(RadioMenuButton<String>(
      value: p.resolution,
      groupValue: currentRes,
      closeOnActivate: true,
      onChanged: (val) {
        if (val != null) _setVdResolution(id, val);
        clickCallBack?.call();
      },
      child: Text('${p.label}  ${p.resolution}'),
    ));
  }

  return SubmenuButton(
    menuChildren: items,
    child: Text('${translate("Resolution")}: $currentLabel'),
  );
}

Widget _buildVdResolutionExpansionMobile({
  required String id,
  required String currentRes,
  required String currentLabel,
  VoidCallback? clickCallBack,
}) {
  final tiles = <Widget>[];
  tiles.add(RadioListTile<String>(
    value: kVdResolutionAuto,
    groupValue: currentRes,
    title: Text(translate('Auto')),
    dense: true,
    onChanged: (val) {
      if (val != null) _setVdResolution(id, val);
      clickCallBack?.call();
    },
  ));
  String? lastCat;
  for (final p in kVdResolutionPresets) {
    if (p.category != lastCat) {
      tiles.add(Padding(
        padding: const EdgeInsets.only(left: 16, top: 8, bottom: 4),
        child: Text(p.category,
            style: const TextStyle(fontSize: 12, color: Colors.grey)),
      ));
      lastCat = p.category;
    }
    tiles.add(RadioListTile<String>(
      value: p.resolution,
      groupValue: currentRes,
      title: Text('${p.label}  ${p.resolution}'),
      dense: true,
      onChanged: (val) {
        if (val != null) _setVdResolution(id, val);
        clickCallBack?.call();
      },
    ));
  }
  return ExpansionTile(
    title: Text('${translate("Resolution")}: $currentLabel'),
    children: tiles,
  );
}

// ─────────────────────────────────────────────────────────────────────────────

bool isEditOsPassword = false;

class TTextMenu {
  final Widget child;
  final VoidCallback? onPressed;
  Widget? trailingIcon;
  bool divider;
  /// 绑定的快捷键动作 id；为空表示这一项不参与快捷键
  final String? actionId;
  TTextMenu(
      {required this.child,
      required this.onPressed,
      this.trailingIcon,
      this.divider = false,
      this.actionId});

  Widget getChild() {
    if (trailingIcon != null) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          child,
          trailingIcon!,
        ],
      );
    } else {
      return child;
    }
  }
}

class TRadioMenu<T> {
  final Widget child;
  final T value;
  final T groupValue;
  final ValueChanged<T?>? onChanged;
  /// 绑定的快捷键动作 id；为空表示这一项不参与快捷键
  final String? actionId;

  TRadioMenu(
      {required this.child,
      required this.value,
      required this.groupValue,
      required this.onChanged,
      this.actionId});
}

class TToggleMenu {
  final Widget child;
  final bool value;
  final ValueChanged<bool?>? onChanged;
  /// 绑定的快捷键动作 id；为空表示这一项不参与快捷键
  final String? actionId;
  TToggleMenu(
      {required this.child,
      required this.value,
      required this.onChanged,
      this.actionId});
}

/// `toolbarControls` 独占注册的动作 id。每次调用先整体清空，避免上一轮菜单
/// 留下的闭包存活。由 `registerSessionShortcutActions` 注册的动作绝不能
/// 出现在这里。`kShortcutActionToggleRecording` 是平台条件注册，单独处理。
const _kToolbarOwnedActionIds = <String>[
  kShortcutActionSendCtrlAltDel,
  kShortcutActionRestartRemote,
  kShortcutActionInsertLock,
  kShortcutActionToggleBlockInput,
  kShortcutActionSwitchSides,
  kShortcutActionRefresh,
  kShortcutActionScreenshot,
  kShortcutActionResetCanvas,
  kShortcutActionSendClipboardKeystrokes,
];

const _kToolbarViewStyleActionIds = <String>[
  kShortcutActionViewModeOriginal,
  kShortcutActionViewModeAdaptive,
  kShortcutActionViewModeCustom,
];

const _kToolbarImageQualityActionIds = <String>[
  kShortcutActionImageQualityBest,
  kShortcutActionImageQualityBalanced,
  kShortcutActionImageQualityLow,
];

const _kToolbarCodecActionIds = <String>[
  kShortcutActionCodecAuto,
  kShortcutActionCodecVp8,
  kShortcutActionCodecVp9,
  kShortcutActionCodecAv1,
  kShortcutActionCodecH264,
  kShortcutActionCodecH265,
];

const _kToolbarKeyboardToggleActionIds = <String>[
  kShortcutActionToggleSwapCtrlCmd,
  kShortcutActionToggleSwapLeftRightMouse,
];

const _kToolbarCursorActionIds = <String>[
  kShortcutActionToggleShowRemoteCursor,
  kShortcutActionToggleFollowRemoteCursor,
  kShortcutActionToggleFollowRemoteWindow,
  kShortcutActionToggleZoomCursor,
];

const _kToolbarDisplayToggleActionIds = <String>[
  kShortcutActionToggleQualityMonitor,
  kShortcutActionToggleMute,
  kShortcutActionToggleEnableFileCopyPaste,
  kShortcutActionToggleDisableClipboard,
  kShortcutActionToggleLockAfterSessionEnd,
  kShortcutActionToggleTrueColor,
];

/// 把每个带 tag 的菜单项的 onChanged 注册进当前会话的 [ShortcutModel]。
/// 直接返回 [menus]，方便调用方写 `return [...]`。
List<TToggleMenu> _registerToggleMenuShortcuts(
  FFI ffi,
  List<TToggleMenu> menus, {
  List<String> ownedActionIds = const [],
}) {
  for (final actionId in ownedActionIds) {
    ffi.shortcutModel.unregister(actionId);
  }
  for (final menu in menus) {
    final actionId = menu.actionId;
    if (actionId == null) continue;
    final onChanged = menu.onChanged;
    if (onChanged == null) {
      ffi.shortcutModel.unregister(actionId);
    } else {
      final value = menu.value;
      ffi.shortcutModel.register(actionId, () => onChanged(!value));
    }
  }
  return menus;
}

/// [_registerToggleMenuShortcuts] 的 Radio 版本。
List<TRadioMenu<T>> _registerRadioMenuShortcuts<T>(
  FFI ffi,
  List<TRadioMenu<T>> menus, {
  List<String> ownedActionIds = const [],
}) {
  for (final actionId in ownedActionIds) {
    ffi.shortcutModel.unregister(actionId);
  }
  for (final menu in menus) {
    final actionId = menu.actionId;
    if (actionId == null) continue;
    final onChanged = menu.onChanged;
    if (onChanged == null) {
      ffi.shortcutModel.unregister(actionId);
    } else {
      final value = menu.value;
      ffi.shortcutModel.register(actionId, () => onChanged(value));
    }
  }
  return menus;
}

handleOsPasswordEditIcon(
    SessionID sessionId, OverlayDialogManager dialogManager) {
  isEditOsPassword = true;
  showSetOSPassword(
      sessionId, false, dialogManager, null, () => isEditOsPassword = false);
}

handleOsPasswordAction(
    SessionID sessionId, OverlayDialogManager dialogManager) async {
  if (isEditOsPassword) {
    isEditOsPassword = false;
    return;
  }
  final password =
      await bind.sessionGetOption(sessionId: sessionId, arg: 'os-password') ??
          '';
  if (password.isEmpty) {
    showSetOSPassword(sessionId, true, dialogManager, password,
        () => isEditOsPassword = false);
  } else {
    bind.sessionInputOsPassword(sessionId: sessionId, value: password);
  }
}

List<TTextMenu> toolbarControls(BuildContext context, String id, FFI ffi) {
  final ffiModel = ffi.ffiModel;
  final pi = ffiModel.pi;
  final perms = ffiModel.permissions;
  final sessionId = ffi.sessionId;
  final isDefaultConn = ffi.connType == ConnType.defaultConn;

  // 重建菜单前先清掉上一轮的注册，这样会话中途打开快捷键也能立刻生效。
  for (final actionId in _kToolbarOwnedActionIds) {
    ffi.shortcutModel.unregister(actionId);
  }
  // 桌面端的 toggle_recording 由 registerSessionShortcutActions 负责，
  // 这里只处理移动端，别碰桌面端的注册。
  if (!(isDesktop || isWeb)) {
    ffi.shortcutModel.unregister(kShortcutActionToggleRecording);
  }

  List<TTextMenu> v = [];
  // elevation
  if (isDefaultConn &&
      perms['keyboard'] != false &&
      ffi.elevationModel.showRequestMenu) {
    v.add(
      TTextMenu(
          child: Text(translate('Request Elevation')),
          onPressed: () =>
              showRequestElevationDialog(sessionId, ffi.dialogManager)),
    );
  }
  // osAccount / osPassword
  if (isDefaultConn &&
      perms['keyboard'] != false &&
      bind.mainGetBuildinOption(key: kOptionHideToolbarOsPassword) != 'Y') {
    v.add(
      TTextMenu(
        child: Row(children: [
          Text(translate(pi.isHeadless ? 'OS Account' : 'OS Password')),
        ]),
        trailingIcon: Transform.scale(
          scale: (isDesktop || isWebDesktop) ? 0.8 : 1,
          child: IconButton(
            onPressed: () {
              if (isMobile && Navigator.canPop(context)) {
                Navigator.pop(context);
              }
              if (pi.isHeadless) {
                showSetOSAccount(sessionId, ffi.dialogManager);
              } else {
                handleOsPasswordEditIcon(sessionId, ffi.dialogManager);
              }
            },
            icon: Icon(Icons.edit, color: isMobile ? MyTheme.accent : null),
          ),
        ),
        onPressed: () => pi.isHeadless
            ? showSetOSAccount(sessionId, ffi.dialogManager)
            : handleOsPasswordAction(sessionId, ffi.dialogManager),
      ),
    );
  }
  // paste
  if (isDefaultConn &&
      pi.platform != kPeerPlatformAndroid &&
      perms['keyboard'] != false &&
      bind.mainGetBuildinOption(key: kOptionHideToolbarSendClipboardKeystrokes) !=
          'Y') {
    v.add(TTextMenu(
        child: Text(translate('Send clipboard keystrokes')),
        actionId: kShortcutActionSendClipboardKeystrokes,
        onPressed: () async {
          ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
          if (data != null && data.text != null) {
            bind.sessionInputString(
                sessionId: sessionId, value: data.text ?? "");
          }
        }));
  }
  // reset canvas
  if (isDefaultConn && isMobile) {
    v.add(TTextMenu(
        child: Text(translate('Reset canvas')),
        actionId: kShortcutActionResetCanvas,
        onPressed: () => ffi.cursorModel.reset()));
  }

  // https://github.com/rustdesk/rustdesk/pull/9731
  // Does not work for connection established by "accept".
  connectWithToken(
      {bool isFileTransfer = false,
      bool isViewCamera = false,
      bool isTcpTunneling = false,
      bool isTerminal = false}) {
    final connToken = bind.sessionGetConnToken(sessionId: ffi.sessionId);
    connect(context, id,
        isFileTransfer: isFileTransfer,
        isViewCamera: isViewCamera,
        isTerminal: isTerminal,
        isTcpTunneling: isTcpTunneling,
        connToken: connToken);
  }

  if (isDefaultConn && isDesktop) {
    v.add(
      TTextMenu(
          child: Text(translate('Transfer file')),
          onPressed: () => connectWithToken(isFileTransfer: true)),
    );
    if (bind.mainGetBuildinOption(key: kOptionHideToolbarViewCamera) != 'Y' &&
        !isViewCameraMenuHidden()) {
      v.add(
        TTextMenu(
            child: Text(translate('View camera')),
            onPressed: () => connectWithToken(isViewCamera: true)),
      );
    }
    if (bind.mainGetBuildinOption(key: kOptionHideToolbarTerminal) != 'Y' &&
        !isTerminalMenuHidden()) {
      v.add(
        TTextMenu(
            child: Text('${translate('Terminal')} (beta)'),
            onPressed: () => connectWithToken(isTerminal: true)),
      );
    }
    if (bind.mainGetBuildinOption(key: kOptionHideToolbarTcpTunneling) != 'Y' &&
        !isTcpTunnelingMenuHidden()) {
      v.add(
        TTextMenu(
            child: Text(translate('TCP tunneling')),
            onPressed: () => connectWithToken(isTcpTunneling: true)),
      );
    }
  }
  // note
  if (isDefaultConn && !bind.isDisableAccount()) {
    v.add(
      TTextMenu(
          child: Text(translate('Note')),
          onPressed: () async {
            bool isLogin =
                bind.mainGetLocalOption(key: 'access_token').isNotEmpty;
            if (!isLogin) {
              final res = await loginDialog();
              if (res != true) return;
              // Desktop: send message to main window to refresh login status
              // Web: login is required before connection, so no need to refresh
              // Mobile: same isolate, no need to send message
              if (isDesktop) {
                rustDeskWinManager.call(
                    WindowType.Main, kWindowRefreshCurrentUser, "");
              }
            }
            showAuditDialog(ffi);
          }),
    );
  }
  // divider
  if (isDefaultConn && (isDesktop || isWebDesktop)) {
    v.add(TTextMenu(child: Offstage(), onPressed: () {}, divider: true));
  }
  // ctrlAltDel
  if (isDefaultConn &&
      !ffiModel.viewOnly &&
      ffiModel.keyboard &&
      (pi.platform == kPeerPlatformLinux || pi.sasEnabled)) {
    v.add(
      TTextMenu(
          child: Text('${translate("Insert Ctrl + Alt + Del")}'),
          actionId: kShortcutActionSendCtrlAltDel,
          onPressed: () => bind.sessionCtrlAltDel(sessionId: sessionId)),
    );
  }
  // restart
  if (isDefaultConn &&
      perms['restart'] != false &&
      (pi.platform == kPeerPlatformLinux ||
          pi.platform == kPeerPlatformWindows ||
          pi.platform == kPeerPlatformMacOS)) {
    v.add(
      TTextMenu(
          child: Text(translate('Restart remote device')),
          actionId: kShortcutActionRestartRemote,
          onPressed: () =>
              showRestartRemoteDevice(pi, id, sessionId, ffi.dialogManager)),
    );
  }
  // insertLock
  if (isDefaultConn && !ffiModel.viewOnly && ffi.ffiModel.keyboard) {
    v.add(
      TTextMenu(
          child: Text(translate('Insert Lock')),
          actionId: kShortcutActionInsertLock,
          onPressed: () => bind.sessionLockScreen(sessionId: sessionId)),
    );
  }
  // blockUserInput
  if (isDefaultConn &&
      ffi.ffiModel.keyboard &&
      ffi.ffiModel.permissions['block_input'] != false &&
      pi.platform == kPeerPlatformWindows) // privacy-mode != true ??
  {
    v.add(TTextMenu(
        child: Obx(() => Text(translate(
            '${BlockInputState.find(id).value ? 'Unb' : 'B'}lock user input'))),
        actionId: kShortcutActionToggleBlockInput,
        onPressed: () {
          RxBool blockInput = BlockInputState.find(id);
          bind.sessionToggleOption(
              sessionId: sessionId,
              value: '${blockInput.value ? 'un' : ''}block-input');
          blockInput.value = !blockInput.value;
        }));
  }
  // switchSides
  if (isDefaultConn &&
      isDesktop &&
      ffiModel.keyboard &&
      pi.platform != kPeerPlatformAndroid &&
      pi.platform != kPeerPlatformMacOS &&
      versionCmp(pi.version, '1.2.0') >= 0 &&
      bind.peerGetSessionsCount(id: id, connType: ffi.connType.index) == 1 &&
      bind.mainGetBuildinOption(key: kOptionHideToolbarSwitchSides) != 'Y') {
    v.add(TTextMenu(
        child: Text(translate('Switch Sides')),
        actionId: kShortcutActionSwitchSides,
        onPressed: () =>
            showConfirmSwitchSidesDialog(sessionId, id, ffi.dialogManager)));
  }
  // refresh
  if (pi.version.isNotEmpty) {
    v.add(TTextMenu(
      child: Text(translate('Refresh')),
      actionId: kShortcutActionRefresh,
      onPressed: () => sessionRefreshVideo(sessionId, pi),
    ));
  }
  // record
  if (!(isDesktop || isWeb) &&
      (ffi.recordingModel.start || (perms["recording"] != false))) {
    v.add(TTextMenu(
        child: Row(
          children: [
            Text(translate(ffi.recordingModel.start
                ? 'Stop session recording'
                : 'Start session recording')),
            Padding(
              padding: EdgeInsets.only(left: 12),
              child: Icon(
                  ffi.recordingModel.start
                      ? Icons.pause_circle_filled
                      : Icons.videocam_outlined,
                  color: MyTheme.accent),
            )
          ],
        ),
        actionId: kShortcutActionToggleRecording,
        onPressed: () => ffi.recordingModel.toggle()));
  }

  // to-do:
  // 1. Web desktop
  // 2. Mobile, copy the image to the clipboard
  if (isDesktop) {
    final isScreenshotSupported = bind.sessionGetCommonSync(
        sessionId: sessionId, key: 'is_screenshot_supported', param: '');
    if ('true' == isScreenshotSupported &&
        bind.mainGetBuildinOption(key: kOptionHideToolbarScreenshot) != 'Y') {
      v.add(TTextMenu(
        child: Text(ffi.ffiModel.timerScreenshot != null
            ? '${translate('Taking screenshot')} ...'
            : translate('Take screenshot')),
        actionId: kShortcutActionScreenshot,
        onPressed: ffi.ffiModel.timerScreenshot != null
            ? null
            : () {
                if (pi.currentDisplay == kAllDisplayValue) {
                  msgBox(
                      sessionId,
                      'custom-nook-nocancel-hasclose-info',
                      'Take screenshot',
                      'screenshot-merged-screen-not-supported-tip',
                      '',
                      ffi.dialogManager);
                } else {
                  bind.sessionTakeScreenshot(
                      sessionId: sessionId, display: pi.currentDisplay);
                  ffi.ffiModel.timerScreenshot =
                      Timer(Duration(seconds: 30), () {
                    ffi.ffiModel.timerScreenshot = null;
                  });
                }
              },
      ));
    }
  }
  // fingerprint
  if (!(isDesktop || isWebDesktop)) {
    v.add(TTextMenu(
      child: Text(translate('Copy Fingerprint')),
      onPressed: () => onCopyFingerprint(FingerprintState.find(id).value),
    ));
  }
  return v;
}

Future<List<TRadioMenu<String>>> toolbarViewStyle(
    BuildContext context, String id, FFI ffi) async {
  final groupValue =
      await bind.sessionGetViewStyle(sessionId: ffi.sessionId) ?? '';
  void onChanged(String? value) async {
    if (value == null) return;
    bind
        .sessionSetViewStyle(sessionId: ffi.sessionId, value: value)
        .then((_) => ffi.canvasModel.updateViewStyle());
  }

  return _registerRadioMenuShortcuts(ffi, [
    TRadioMenu<String>(
        child: Text(translate('Scale original')),
        value: kRemoteViewStyleOriginal,
        groupValue: groupValue,
        onChanged: onChanged,
        actionId: kShortcutActionViewModeOriginal),
    TRadioMenu<String>(
        child: Text(translate('Scale adaptive')),
        value: kRemoteViewStyleAdaptive,
        groupValue: groupValue,
        onChanged: onChanged,
        actionId: kShortcutActionViewModeAdaptive),
    TRadioMenu<String>(
        child: Text(translate('Scale native')),
        value: kRemoteViewStyleNative,
        groupValue: groupValue,
        onChanged: onChanged),
    TRadioMenu<String>(
        child: Text(translate('Scale custom')),
        value: kRemoteViewStyleCustom,
        groupValue: groupValue,
        onChanged: onChanged,
        actionId: kShortcutActionViewModeCustom)
  ], ownedActionIds: _kToolbarViewStyleActionIds);
}

Future<List<TRadioMenu<String>>> toolbarImageQuality(
    BuildContext context, String id, FFI ffi) async {
  final groupValue =
      await bind.sessionGetImageQuality(sessionId: ffi.sessionId) ?? '';
  onChanged(String? value) async {
    if (value == null) return;
    await bind.sessionSetImageQuality(sessionId: ffi.sessionId, value: value);
  }

  return _registerRadioMenuShortcuts(ffi, [
    TRadioMenu<String>(
        child: Text(translate('Good image quality')),
        value: kRemoteImageQualityBest,
        groupValue: groupValue,
        onChanged: onChanged,
        actionId: kShortcutActionImageQualityBest),
    TRadioMenu<String>(
        child: Text(translate('Balanced')),
        value: kRemoteImageQualityBalanced,
        groupValue: groupValue,
        onChanged: onChanged,
        actionId: kShortcutActionImageQualityBalanced),
    TRadioMenu<String>(
        child: Text(translate('Optimize reaction time')),
        value: kRemoteImageQualityLow,
        groupValue: groupValue,
        onChanged: onChanged,
        actionId: kShortcutActionImageQualityLow),
    TRadioMenu<String>(
      child: Text(translate('Custom')),
      value: kRemoteImageQualityCustom,
      groupValue: groupValue,
      onChanged: (value) {
        onChanged(value);
        customImageQualityDialog(ffi.sessionId, id, ffi);
      },
    ),
  ], ownedActionIds: _kToolbarImageQualityActionIds);
}

Future<List<TRadioMenu<String>>> toolbarCodec(
    BuildContext context, String id, FFI ffi) async {
  final sessionId = ffi.sessionId;
  final alternativeCodecs =
      await bind.sessionAlternativeCodecs(sessionId: sessionId);
  final groupValue = await bind.sessionGetOption(
          sessionId: sessionId, arg: kOptionCodecPreference) ??
      '';
  final List<bool> codecs = [];
  try {
    final Map codecsJson = jsonDecode(alternativeCodecs);
    final vp8 = codecsJson['vp8'] ?? false;
    final av1 = codecsJson['av1'] ?? false;
    final h264 = codecsJson['h264'] ?? false;
    final h265 = codecsJson['h265'] ?? false;
    codecs.add(vp8);
    codecs.add(av1);
    codecs.add(h264);
    codecs.add(h265);
  } catch (e) {
    debugPrint("Show Codec Preference err=$e");
  }
  final visible =
      codecs.length == 4 && (codecs[0] || codecs[1] || codecs[2] || codecs[3]);
  if (!visible) return [];
  onChanged(String? value) async {
    if (value == null) return;
    await bind.sessionPeerOption(
        sessionId: sessionId, name: kOptionCodecPreference, value: value);
    bind.sessionChangePreferCodec(sessionId: sessionId);
  }

  TRadioMenu<String> radio(String label, String value, bool enabled) {
    return TRadioMenu<String>(
        child: Text(label),
        value: value,
        groupValue: groupValue,
        onChanged: enabled ? onChanged : null);
  }

  var autoLabel = translate('Auto');
  if (groupValue == 'auto' &&
      ffi.qualityMonitorModel.data.codecFormat != null) {
    autoLabel = '$autoLabel (${ffi.qualityMonitorModel.data.codecFormat})';
  }
  return [
    radio(autoLabel, 'auto', true),
    if (codecs[0]) radio('VP8', 'vp8', codecs[0]),
    radio('VP9', 'vp9', true),
    if (codecs[1]) radio('AV1', 'av1', codecs[1]),
    if (codecs[2]) radio('H264', 'h264', codecs[2]),
    if (codecs[3]) radio('H265', 'h265', codecs[3]),
  ];
}

Future<List<TToggleMenu>> toolbarCursor(
    BuildContext context, String id, FFI ffi) async {
  List<TToggleMenu> v = [];
  final ffiModel = ffi.ffiModel;
  final pi = ffiModel.pi;
  final sessionId = ffi.sessionId;

  // show remote cursor
  if (pi.platform != kPeerPlatformAndroid &&
      !ffi.canvasModel.cursorEmbedded &&
      !pi.isWayland) {
    final state = ShowRemoteCursorState.find(id);
    final lockState = ShowRemoteCursorLockState.find(id);
    final enabled = !ffiModel.viewOnly;
    final option = 'show-remote-cursor';
    if (pi.currentDisplay == kAllDisplayValue ||
        bind.sessionIsMultiUiSession(sessionId: sessionId)) {
      lockState.value = false;
    }
    v.add(TToggleMenu(
        child: Text(translate('Show remote cursor')),
        value: state.value,
        actionId: kShortcutActionToggleShowRemoteCursor,
        onChanged: enabled && !lockState.value
            ? (value) async {
                if (value == null) return;
                await bind.sessionToggleOption(
                    sessionId: sessionId, value: option);
                state.value = bind.sessionGetToggleOptionSync(
                    sessionId: sessionId, arg: option);
              }
            : null));
  }
  // follow remote cursor
  if (pi.platform != kPeerPlatformAndroid &&
      !ffi.canvasModel.cursorEmbedded &&
      !pi.isWayland &&
      versionCmp(pi.version, "1.2.4") >= 0 &&
      pi.displays.length > 1 &&
      pi.currentDisplay != kAllDisplayValue &&
      !bind.sessionIsMultiUiSession(sessionId: sessionId)) {
    final option = 'follow-remote-cursor';
    final value =
        bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: option);
    final showCursorOption = 'show-remote-cursor';
    final showCursorState = ShowRemoteCursorState.find(id);
    final showCursorLockState = ShowRemoteCursorLockState.find(id);
    final showCursorEnabled = bind.sessionGetToggleOptionSync(
        sessionId: sessionId, arg: showCursorOption);
    showCursorLockState.value = value;
    if (value && !showCursorEnabled) {
      await bind.sessionToggleOption(
          sessionId: sessionId, value: showCursorOption);
      showCursorState.value = bind.sessionGetToggleOptionSync(
          sessionId: sessionId, arg: showCursorOption);
    }
    v.add(TToggleMenu(
        child: Text(translate('Follow remote cursor')),
        value: value,
        actionId: kShortcutActionToggleFollowRemoteCursor,
        onChanged: (value) async {
          if (value == null) return;
          await bind.sessionToggleOption(sessionId: sessionId, value: option);
          value = bind.sessionGetToggleOptionSync(
              sessionId: sessionId, arg: option);
          showCursorLockState.value = value;
          if (!showCursorEnabled) {
            await bind.sessionToggleOption(
                sessionId: sessionId, value: showCursorOption);
            showCursorState.value = bind.sessionGetToggleOptionSync(
                sessionId: sessionId, arg: showCursorOption);
          }
        }));
  }
  // follow remote window focus
  if (pi.platform != kPeerPlatformAndroid &&
      !ffi.canvasModel.cursorEmbedded &&
      !pi.isWayland &&
      versionCmp(pi.version, "1.2.4") >= 0 &&
      pi.displays.length > 1 &&
      pi.currentDisplay != kAllDisplayValue &&
      !bind.sessionIsMultiUiSession(sessionId: sessionId)) {
    final option = 'follow-remote-window';
    final value =
        bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: option);
    v.add(TToggleMenu(
        child: Text(translate('Follow remote window focus')),
        value: value,
        actionId: kShortcutActionToggleFollowRemoteWindow,
        onChanged: (value) async {
          if (value == null) return;
          await bind.sessionToggleOption(sessionId: sessionId, value: option);
          value = bind.sessionGetToggleOptionSync(
              sessionId: sessionId, arg: option);
        }));
  }
  // zoom cursor
  final viewStyle = await bind.sessionGetViewStyle(sessionId: sessionId) ?? '';
  if (!isMobile &&
      pi.platform != kPeerPlatformAndroid &&
      viewStyle != kRemoteViewStyleOriginal) {
    final option = 'zoom-cursor';
    final peerState = PeerBoolOption.find(id, option);
    v.add(TToggleMenu(
      child: Text(translate('Zoom cursor')),
      value: peerState.value,
      actionId: kShortcutActionToggleZoomCursor,
      onChanged: (value) async {
        if (value == null) return;
        await bind.sessionToggleOption(sessionId: sessionId, value: option);
        peerState.value =
            bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: option);
      },
    ));
  }
  return _registerToggleMenuShortcuts(ffi, v,
      ownedActionIds: _kToolbarCursorActionIds);
}

Future<List<TToggleMenu>> toolbarDisplayToggle(
    BuildContext context, String id, FFI ffi) async {
  List<TToggleMenu> v = [];
  final ffiModel = ffi.ffiModel;
  final pi = ffiModel.pi;
  final perms = ffiModel.permissions;
  final sessionId = ffi.sessionId;
  final isDefaultConn = ffi.connType == ConnType.defaultConn;

  // show quality monitor
  final option = 'show-quality-monitor';
  v.add(TToggleMenu(
      value: bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: option),
      onChanged: (value) async {
        if (value == null) return;
        await bind.sessionToggleOption(sessionId: sessionId, value: option);
        ffi.qualityMonitorModel.checkShowQualityMonitor(sessionId);
      },
      child: Text(translate('Show quality monitor'))));
  // mute
  if (isDefaultConn && perms['audio'] != false) {
    final option = 'disable-audio';
    final value =
        bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: option);
    v.add(TToggleMenu(
        value: value,
        actionId: kShortcutActionToggleMute,
        onChanged: (value) {
          if (value == null) return;
          bind.sessionToggleOption(sessionId: sessionId, value: option);
        },
        child: Text(translate('Mute'))));
  }
  // file copy and paste
  // If the version is less than 1.2.4, file copy and paste is supported on Windows only.
  final isSupportIfPeer_1_2_3 = versionCmp(pi.version, '1.2.4') < 0 &&
      isWindows &&
      pi.platform == kPeerPlatformWindows;
  // If the version is 1.2.4 or later, file copy and paste is supported when kPlatformAdditionsHasFileClipboard is set.
  final isSupportIfPeer_1_2_4 = versionCmp(pi.version, '1.2.4') >= 0 &&
      bind.mainHasFileClipboard() &&
      pi.platformAdditions.containsKey(kPlatformAdditionsHasFileClipboard);
  if (isDefaultConn &&
      ffiModel.keyboard &&
      perms['file'] != false &&
      (isSupportIfPeer_1_2_3 || isSupportIfPeer_1_2_4)) {
    final enabled = !ffiModel.viewOnly;
    final value = bind.sessionGetToggleOptionSync(
        sessionId: sessionId, arg: kOptionEnableFileCopyPaste);
    v.add(TToggleMenu(
        value: value,
        actionId: kShortcutActionToggleEnableFileCopyPaste,
        onChanged: enabled
            ? (value) {
                if (value == null) return;
                bind.sessionToggleOption(
                    sessionId: sessionId, value: kOptionEnableFileCopyPaste);
              }
            : null,
        child: Text(translate('Enable file copy and paste'))));
  }
  // disable clipboard
  if (isDefaultConn && ffiModel.keyboard && perms['clipboard'] != false) {
    final enabled = !ffiModel.viewOnly;
    final option = 'disable-clipboard';
    var value =
        bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: option);
    if (ffiModel.viewOnly) value = true;
    v.add(TToggleMenu(
        value: value,
        actionId: kShortcutActionToggleDisableClipboard,
        onChanged: enabled
            ? (value) {
                if (value == null) return;
                bind.sessionToggleOption(sessionId: sessionId, value: option);
              }
            : null,
        child: Text(translate('Disable clipboard'))));
  }
  // lock after session end
  if (isDefaultConn && ffiModel.keyboard && !ffiModel.isPeerAndroid) {
    final enabled = !ffiModel.viewOnly;
    final option = 'lock-after-session-end';
    final value =
        bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: option);
    v.add(TToggleMenu(
        value: value,
        actionId: kShortcutActionToggleLockAfterSessionEnd,
        onChanged: enabled
            ? (value) {
                if (value == null) return;
                bind.sessionToggleOption(sessionId: sessionId, value: option);
              }
            : null,
        child: Text(translate('Lock after session end'))));
  }

  if (pi.isSupportMultiDisplay &&
      PrivacyModeState.find(id).isEmpty &&
      pi.displaysCount.value > 1 &&
      bind.mainGetUserDefaultOption(key: kKeyShowMonitorsToolbar) == 'Y') {
    final value =
        bind.sessionGetDisplaysAsIndividualWindows(sessionId: ffi.sessionId) ==
            'Y';
    v.add(TToggleMenu(
        value: value,
        onChanged: (value) {
          if (value == null) return;
          bind.sessionSetDisplaysAsIndividualWindows(
              sessionId: sessionId, value: value ? 'Y' : 'N');
        },
        child: Text(translate('Show displays as individual windows'))));
  }

  final isMultiScreens = !isWeb && (await getScreenRectList()).length > 1;
  if (pi.isSupportMultiDisplay && isMultiScreens) {
    final value = bind.sessionGetUseAllMyDisplaysForTheRemoteSession(
            sessionId: ffi.sessionId) ==
        'Y';
    v.add(TToggleMenu(
        value: value,
        onChanged: (value) {
          if (value == null) return;
          bind.sessionSetUseAllMyDisplaysForTheRemoteSession(
              sessionId: sessionId, value: value ? 'Y' : 'N');
        },
        child: Text(translate('Use all my displays for the remote session'))));
  }

  // 444
  final codec_format = ffi.qualityMonitorModel.data.codecFormat;
  if (versionCmp(pi.version, "1.2.4") >= 0 &&
      (codec_format == "AV1" || codec_format == "VP9")) {
    final option = 'i444';
    final value =
        bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: option);
    v.add(TToggleMenu(
        value: value,
        actionId: kShortcutActionToggleTrueColor,
        onChanged: (value) async {
          if (value == null) return;
          await bind.sessionToggleOption(sessionId: sessionId, value: option);
          bind.sessionChangePreferCodec(sessionId: sessionId);
        },
        child: Text(translate('True color (4:4:4)'))));
  }

  if (isDefaultConn && isMobile) {
    v.addAll(toolbarKeyboardToggles(ffi));
  }

  // view mode (mobile only, desktop is in keyboard menu)
  if (isDefaultConn && isMobile && versionCmp(pi.version, '1.2.0') >= 0) {
    v.add(TToggleMenu(
        value: ffiModel.viewOnly,
        onChanged: (value) async {
          if (value == null) return;
          await bind.sessionToggleOption(
              sessionId: ffi.sessionId, value: kOptionToggleViewOnly);
          ffiModel.setViewOnly(id, value);
        },
        child: Text(translate('View Mode'))));
  }
  return _registerToggleMenuShortcuts(ffi, v,
      ownedActionIds: _kToolbarDisplayToggleActionIds);
}

var togglePrivacyModeTime = DateTime.now().subtract(const Duration(hours: 1));

List<TToggleMenu> toolbarPrivacyMode(
    RxString privacyModeState, BuildContext context, String id, FFI ffi) {
  final ffiModel = ffi.ffiModel;
  final pi = ffiModel.pi;
  final sessionId = ffi.sessionId;

  getDefaultMenu(Future<void> Function(SessionID sid, String opt) toggleFunc) {
    final enabled = !ffi.ffiModel.viewOnly;
    return TToggleMenu(
        value: privacyModeState.isNotEmpty,
        onChanged: enabled
            ? (value) {
                if (value == null) return;
                if (ffiModel.pi.currentDisplay != 0 &&
                    ffiModel.pi.currentDisplay != kAllDisplayValue) {
                  msgBox(
                      sessionId,
                      'custom-nook-nocancel-hasclose',
                      'info',
                      'Please switch to Display 1 first',
                      '',
                      ffi.dialogManager);
                  return;
                }
                final option = 'privacy-mode';
                toggleFunc(sessionId, option);
              }
            : null,
        child: Text(translate('Privacy mode')));
  }

  final privacyModeImpls =
      pi.platformAdditions[kPlatformAdditionsSupportedPrivacyModeImpl]
          as List<dynamic>?;
  if (privacyModeImpls == null) {
    return [
      getDefaultMenu((sid, opt) async {
        bind.sessionToggleOption(sessionId: sid, value: opt);
        togglePrivacyModeTime = DateTime.now();
      })
    ];
  }
  if (privacyModeImpls.isEmpty) {
    return [];
  }

  if (privacyModeImpls.length == 1) {
    final implKey = (privacyModeImpls[0] as List<dynamic>)[0] as String;
    return [
      getDefaultMenu((sid, opt) async {
        bind.sessionTogglePrivacyMode(
            sessionId: sid, implKey: implKey, on: privacyModeState.isEmpty);
        togglePrivacyModeTime = DateTime.now();
      })
    ];
  } else {
    return privacyModeImpls.map((e) {
      final implKey = (e as List<dynamic>)[0] as String;
      final implName = (e)[1] as String;
      return TToggleMenu(
          child: Text(translate(implName)),
          value: privacyModeState.value == implKey,
          onChanged: (value) {
            if (value == null) return;
            togglePrivacyModeTime = DateTime.now();
            bind.sessionTogglePrivacyMode(
                sessionId: sessionId, implKey: implKey, on: value);
          });
    }).toList();
  }
}

List<TToggleMenu> toolbarKeyboardToggles(FFI ffi) {
  final ffiModel = ffi.ffiModel;
  final pi = ffiModel.pi;
  final sessionId = ffi.sessionId;
  final isDefaultConn = ffi.connType == ConnType.defaultConn;
  List<TToggleMenu> v = [];

  // swap key
  if (ffiModel.keyboard &&
      ((isMacOS && pi.platform != kPeerPlatformMacOS) ||
          (!isMacOS && pi.platform == kPeerPlatformMacOS))) {
    final option = 'allow_swap_key';
    final value =
        bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: option);
    onChanged(bool? value) {
      if (value == null) return;
      bind.sessionToggleOption(sessionId: sessionId, value: option);
    }

    final enabled = !ffi.ffiModel.viewOnly;
    v.add(TToggleMenu(
        value: value,
        actionId: kShortcutActionToggleSwapCtrlCmd,
        onChanged: enabled ? onChanged : null,
        child: Text(translate('Swap control-command key'))));
  }

  // Relative mouse mode (gaming mode).
  // Only show when server supports MOUSE_TYPE_MOVE_RELATIVE (version >= 1.4.5)
  // Note: This feature is only available in Flutter client. Sciter client does not support this.
  // Web client is not supported yet due to Pointer Lock API integration complexity with Flutter's input system.
  // Wayland is not supported due to cursor warping limitations.
  // Mobile: This option is now in GestureHelp widget, shown only when joystick is visible.
  final isWayland = isDesktop && isLinux && bind.mainCurrentIsWayland();
  if (isDesktop &&
      isDefaultConn &&
      !isWeb &&
      !isWayland &&
      ffiModel.keyboard &&
      !ffiModel.viewOnly &&
      ffi.inputModel.isRelativeMouseModeSupported) {
    v.add(TToggleMenu(
        value: ffi.inputModel.relativeMouseMode.value,
        onChanged: (value) {
          if (value == null) return;
          final previousValue = ffi.inputModel.relativeMouseMode.value;
          final success = ffi.inputModel.setRelativeMouseMode(value);
          if (!success) {
            // Revert the observable toggle to reflect the actual state
            ffi.inputModel.relativeMouseMode.value = previousValue;
          }
        },
        child: Text(translate('Relative mouse mode'))));
  }

  // reverse mouse wheel
  if (ffiModel.keyboard) {
    var optionValue =
        bind.sessionGetReverseMouseWheelSync(sessionId: sessionId) ?? '';
    if (optionValue == '') {
      optionValue = bind.mainGetUserDefaultOption(key: kKeyReverseMouseWheel);
    }
    onChanged(bool? value) async {
      if (value == null) return;
      await bind.sessionSetReverseMouseWheel(
          sessionId: sessionId, value: value ? 'Y' : 'N');
    }

    final enabled = !ffi.ffiModel.viewOnly;
    v.add(TToggleMenu(
        value: optionValue == 'Y',
        onChanged: enabled ? onChanged : null,
        child: Text(translate('Reverse mouse wheel'))));
  }

  // swap left right mouse
  if (ffiModel.keyboard) {
    final option = 'swap-left-right-mouse';
    final value =
        bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: option);
    onChanged(bool? value) {
      if (value == null) return;
      bind.sessionToggleOption(sessionId: sessionId, value: option);
    }

    final enabled = !ffi.ffiModel.viewOnly;
    v.add(TToggleMenu(
        value: value,
        actionId: kShortcutActionToggleSwapLeftRightMouse,
        onChanged: enabled ? onChanged : null,
        child: Text(translate('swap-left-right-mouse'))));
  }
  return _registerToggleMenuShortcuts(ffi, v,
      ownedActionIds: _kToolbarKeyboardToggleActionIds);
}

/// Toggle a virtual display, sending the device's physical resolution first
/// on mobile so the server creates the VD at the correct aspect ratio.
Future<void> toggleVirtualDisplayWithResolution({
  required SessionID sessionId,
  required int index,
  required bool on,
  String? peerId,
}) async {
  if (on && (isAndroid || isIOS)) {
    Size physicalSize = Size.zero;
    String source = 'none';

    // Method 1: Display.size from PlatformDispatcher (native display resolution)
    try {
      final displays = ui.PlatformDispatcher.instance.displays;
      if (displays.isNotEmpty) {
        physicalSize = displays.first.size;
        source = 'Display.size';
      }
    } catch (_) {}

    // Method 2: FlutterView.physicalSize
    if (physicalSize == Size.zero) {
      try {
        final views = ui.PlatformDispatcher.instance.views;
        if (views.isNotEmpty) {
          physicalSize = views.first.physicalSize;
          source = 'FlutterView.physicalSize';
        }
      } catch (_) {}
    }

    // Method 3: deprecated ui.window.physicalSize
    if (physicalSize == Size.zero) {
      physicalSize = ui.window.physicalSize;
      source = 'ui.window.physicalSize';
    }

    debugPrint("VD: physicalSize=$physicalSize (source=$source)");

    final pw = physicalSize.width.toInt();
    final ph = physicalSize.height.toInt();
    // Force landscape: use the larger dimension as width
    final w = pw > ph ? pw : ph;
    final h = pw > ph ? ph : pw;
    if (w > 0 && h > 0) {
      debugPrint("VD: sending #vd_res ${w}x$h (raw=${pw}x$ph)");
      bind.sessionSendChat(sessionId: sessionId, text: "#vd_res ${w}x$h");
      await Future.delayed(const Duration(milliseconds: 500));
    } else {
      debugPrint("VD: WARNING physicalSize is zero, skipping #vd_res");
    }
  } else if (on) {
    // 桌面端：Auto 时取本机主屏物理分辨率，实现"跟随本机"的超级屏
    final selectedRes =
        peerId == null ? kVdResolutionAuto : _getVdResolution(peerId);
    final res = selectedRes == kVdResolutionAuto
        ? clientPrimaryResolution()
        : selectedRes;
    if (res.isNotEmpty) {
      debugPrint(
          "VD: sending #vd_res $res (auto=${selectedRes == kVdResolutionAuto})");
      bind.sessionSendChat(sessionId: sessionId, text: "#vd_res $res");
      await Future.delayed(const Duration(milliseconds: 500));
    }
  }
  bind.sessionToggleVirtualDisplay(sessionId: sessionId, index: index, on: on);
}

/// 超级屏是否可用：独立功能，只对 RustDesk IDD 虚拟屏生效。
///
/// 和 `showVirtualDisplayMenu` 的区别：超级屏是 Windows + RustDesk IDD 专属，
/// EVDI / CGVirtual / Amyuni 都没有这个能力（它们没有"独占桌面"这套逻辑）。
bool showSuperScreenMenu(FFI ffi) {
  final pi = ffi.ffiModel.pi;
  if (pi.platform != kPeerPlatformWindows) return false;
  if (!pi.isInstalled) return false;
  return pi.isRustDeskIdd;
}

/// 超级屏是否已开启（RustDesk IDD 的 1 号虚拟屏 == 超级屏）。
bool isSuperScreenOn(FFI ffi) =>
    ffi.ffiModel.pi.RustDeskVirtualDisplays.contains(1);

/// 独立"超级屏"菜单项的子项：分辨率选择 + 开关。
///
/// 从"虚拟显示器"里拆出来，是因为它是完全不同的使用场景：
/// 虚拟显示器 = 给被控机加一块扩展屏；
/// 超级屏     = 把被控机桌面整个搬到一块按客户端分辨率生成的屏上（独占）。
List<Widget> getSuperScreenMenuChildren(
    FFI ffi, String id, VoidCallback? clickCallBack) {
  if (!showSuperScreenMenu(ffi)) return [];
  final privacyModeState = PrivacyModeState.find(id);
  return [
    _buildVdResolutionPicker(ffi: ffi, id: id, clickCallBack: clickCallBack),
    const Divider(),
    Obx(() => CkbMenuButton(
          value: isSuperScreenOn(ffi),
          onChanged: privacyModeState.isNotEmpty
              ? null
              : (bool? value) async {
                  if (value == null) return;
                  await toggleVirtualDisplayWithResolution(
                    sessionId: ffi.sessionId,
                    index: 1,
                    on: value,
                    peerId: id,
                  );
                  clickCallBack?.call();
                },
          child: Text(translate('Super screen')),
          ffi: ffi,
        )),
  ];
}

/// 把每个 toolbar helper 跑一遍，触发它们的注册副作用，这样用户不用先打开
/// 对应子菜单，第一次按键就能命中快捷键。移动端通过 toolbarDisplayToggle
/// 的 isMobile 分支拿到 toolbarKeyboardToggles，这里别再调一次，否则重复注册。
void registerToolbarShortcuts(BuildContext context, String id, FFI ffi) {
  // 只重建被触发那个动作的菜单，让权限/能力变化和临时禁用状态
  // 不用打开工具栏也能生效。
  void register(List<String> actions, FutureOr<Object> Function() refresh) {
    ffi.shortcutModel.registerRefresher(actions, () async {
      if (!context.mounted || ffi.closed) {
        ffi.shortcutModel.clear();
        return;
      }
      await refresh();
    });
  }

  register([
    ..._kToolbarOwnedActionIds,
    if (!(isDesktop || isWeb)) kShortcutActionToggleRecording,
  ], () => toolbarControls(context, id, ffi));
  register(_kToolbarKeyboardToggleActionIds, () => toolbarKeyboardToggles(ffi));
  register(_kToolbarCursorActionIds, () => toolbarCursor(context, id, ffi));
  register(_kToolbarDisplayToggleActionIds,
      () => toolbarDisplayToggle(context, id, ffi));
  register(_kToolbarViewStyleActionIds, () => toolbarViewStyle(context, id, ffi));
  register(_kToolbarImageQualityActionIds,
      () => toolbarImageQuality(context, id, ffi));
  register(_kToolbarCodecActionIds, () => toolbarCodec(context, id, ffi));

  if (isDesktop) toolbarKeyboardToggles(ffi);
  unawaited(toolbarCursor(context, id, ffi));
  unawaited(toolbarDisplayToggle(context, id, ffi));
  unawaited(toolbarViewStyle(context, id, ffi));
  unawaited(toolbarImageQuality(context, id, ffi));
  unawaited(toolbarCodec(context, id, ffi));
  toolbarPrivacyMode(PrivacyModeState.find(id), context, id, ffi);
}

bool showVirtualDisplayMenu(FFI ffi) {
  final pi = ffi.ffiModel.pi;
  // Linux with EVDI
  if (pi.platform == kPeerPlatformLinux && pi.isEvdi) {
    return true;
  }
  // macOS with CGVirtualDisplay
  if (pi.platform == kPeerPlatformMacOS && pi.isCgVirtual) {
    return true;
  }
  // Windows with IDD
  if (pi.platform != kPeerPlatformWindows) {
    return false;
  }
  if (!pi.isInstalled) {
    return false;
  }
  if (pi.isRustDeskIdd || pi.isAmyuniIdd) {
    return true;
  }
  return false;
}

List<Widget> getVirtualDisplayMenuChildren(
    FFI ffi, String id, VoidCallback? clickCallBack) {
  if (!showVirtualDisplayMenu(ffi)) {
    return [];
  }
  final pi = ffi.ffiModel.pi;
  final privacyModeState = PrivacyModeState.find(id);
  if (pi.isEvdi) {
    final count = ffi.ffiModel.pi.evdiVirtualDisplayCount;
    final children = <Widget>[
      _buildVdResolutionPicker(
          ffi: ffi, id: id, clickCallBack: clickCallBack),
      const Divider(),
      Obx(() => Row(
            children: [
              TextButton(
                onPressed: privacyModeState.isNotEmpty || count == 0
                    ? null
                    : () {
                        bind.sessionToggleVirtualDisplay(
                            sessionId: ffi.sessionId, index: 0, on: false);
                        clickCallBack?.call();
                      },
                child: Icon(Icons.remove),
              ),
              Text(count.toString()),
              TextButton(
                onPressed: privacyModeState.isNotEmpty || count == kMaxVirtualDisplayCount
                    ? null
                    : () async {
                        await toggleVirtualDisplayWithResolution(
                            sessionId: ffi.sessionId,
                            index: 0,
                            on: true,
                            peerId: id);
                        clickCallBack?.call();
                      },
                child: Icon(Icons.add),
              ),
            ],
          )),
      Divider(),
      Obx(() => MenuButton(
            onPressed: privacyModeState.isNotEmpty || count == 0
                ? null
                : () {
                    bind.sessionToggleVirtualDisplay(
                        sessionId: ffi.sessionId,
                        index: kAllVirtualDisplay,
                        on: false);
                    clickCallBack?.call();
                  },
            ffi: ffi,
            child: Text(translate('Plug out all')),
          )),
      Divider(),
      CkbMenuButton(
        value: bind.sessionGetToggleOptionSync(
            sessionId: ffi.sessionId, arg: kOptionAutoVirtualDisplay),
        onChanged: (bool? value) {
          if (value != null) {
            bind.sessionToggleOption(
                sessionId: ffi.sessionId, value: kOptionAutoVirtualDisplay);
            clickCallBack?.call();
          }
        },
        child: Text(translate('Auto virtual display on connect')),
        ffi: ffi,
      ),
    ];
    return children;
  }
  if (pi.isRustDeskIdd) {
    final virtualDisplays = ffi.ffiModel.pi.RustDeskVirtualDisplays;
    final children = <Widget>[
      _buildVdResolutionPicker(
          ffi: ffi, id: id, clickCallBack: clickCallBack),
      const Divider(),
    ];
    // 超级屏已经提到外层独立菜单（见 getSuperScreenMenuChildren），
    // 这里只列普通虚拟屏，索引仍然从 2 开始（1 被超级屏占用）。
    for (var i = 1; i < kMaxVirtualDisplayCount; i++) {
      children.add(Obx(() => CkbMenuButton(
            value: virtualDisplays.contains(i + 1),
            onChanged: privacyModeState.isNotEmpty
                ? null
                : (bool? value) async {
                    if (value != null) {
                      await toggleVirtualDisplayWithResolution(
                          sessionId: ffi.sessionId,
                          index: i + 1,
                          on: value,
                          peerId: id);
                      clickCallBack?.call();
                    }
                  },
            child: Text('${translate('Virtual display')} ${i + 1}'),
            ffi: ffi,
          )));
    }
    children.add(Divider());
    children.add(Obx(() => MenuButton(
          onPressed: privacyModeState.isNotEmpty
              ? null
              : () {
                  bind.sessionToggleVirtualDisplay(
                      sessionId: ffi.sessionId,
                      index: kAllVirtualDisplay,
                      on: false);
                  clickCallBack?.call();
                },
          ffi: ffi,
          child: Text(translate('Plug out all')),
        )));
    return children;
  }
  if (pi.isAmyuniIdd) {
    final count = ffi.ffiModel.pi.amyuniVirtualDisplayCount;
    final children = <Widget>[
      _buildVdResolutionPicker(
          ffi: ffi, id: id, clickCallBack: clickCallBack),
      const Divider(),
      Obx(() => Row(
            children: [
              TextButton(
                onPressed: privacyModeState.isNotEmpty || count == 0
                    ? null
                    : () {
                        bind.sessionToggleVirtualDisplay(
                            sessionId: ffi.sessionId, index: 0, on: false);
                        clickCallBack?.call();
                      },
                child: Icon(Icons.remove),
              ),
              Text(count.toString()),
              TextButton(
                onPressed: privacyModeState.isNotEmpty || count == 4
                    ? null
                    : () async {
                        await toggleVirtualDisplayWithResolution(
                            sessionId: ffi.sessionId,
                            index: 0,
                            on: true,
                            peerId: id);
                        clickCallBack?.call();
                      },
                child: Icon(Icons.add),
              ),
            ],
          )),
      Divider(),
      Obx(() => MenuButton(
            onPressed: privacyModeState.isNotEmpty || count == 0
                ? null
                : () {
                    bind.sessionToggleVirtualDisplay(
                        sessionId: ffi.sessionId,
                        index: kAllVirtualDisplay,
                        on: false);
                    clickCallBack?.call();
                  },
            ffi: ffi,
            child: Text(translate('Plug out all')),
          )),
      Divider(),
      CkbMenuButton(
        value: bind.sessionGetToggleOptionSync(
            sessionId: ffi.sessionId, arg: kOptionAutoVirtualDisplay),
        onChanged: (bool? value) {
          if (value != null) {
            bind.sessionToggleOption(
                sessionId: ffi.sessionId, value: kOptionAutoVirtualDisplay);
            clickCallBack?.call();
          }
        },
        child: Text(translate('Auto virtual display on connect')),
        ffi: ffi,
      ),
    ];
    return children;
  }
  if (pi.isCgVirtual) {
    final count = ffi.ffiModel.pi.cgVirtualDisplayCount;
    final children = <Widget>[
      _buildVdResolutionPicker(
          ffi: ffi, id: id, clickCallBack: clickCallBack),
      const Divider(),
      Obx(() => Row(
            children: [
              TextButton(
                onPressed: privacyModeState.isNotEmpty || count == 0
                    ? null
                    : () {
                        bind.sessionToggleVirtualDisplay(
                            sessionId: ffi.sessionId, index: 0, on: false);
                        clickCallBack?.call();
                      },
                child: Icon(Icons.remove),
              ),
              Text(count.toString()),
              TextButton(
                onPressed:
                    privacyModeState.isNotEmpty || count == kMaxVirtualDisplayCount
                        ? null
                        : () async {
                            await toggleVirtualDisplayWithResolution(
                                sessionId: ffi.sessionId,
                                index: 0,
                                on: true,
                                peerId: id);
                            clickCallBack?.call();
                          },
                child: Icon(Icons.add),
              ),
            ],
          )),
      Divider(),
      Obx(() => MenuButton(
            onPressed: privacyModeState.isNotEmpty || count == 0
                ? null
                : () {
                    bind.sessionToggleVirtualDisplay(
                        sessionId: ffi.sessionId,
                        index: kAllVirtualDisplay,
                        on: false);
                    clickCallBack?.call();
                  },
            ffi: ffi,
            child: Text(translate('Plug out all')),
          )),
      Divider(),
      CkbMenuButton(
        value: bind.sessionGetToggleOptionSync(
            sessionId: ffi.sessionId, arg: kOptionAutoVirtualDisplay),
        onChanged: (bool? value) {
          if (value != null) {
            bind.sessionToggleOption(
                sessionId: ffi.sessionId, value: kOptionAutoVirtualDisplay);
            clickCallBack?.call();
          }
        },
        child: Text(translate('Auto virtual display on connect')),
        ffi: ffi,
      ),
    ];
    return children;
  }
  return [];
}

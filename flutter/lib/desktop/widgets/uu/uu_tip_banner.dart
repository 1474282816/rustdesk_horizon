import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/uu_theme.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/widgets/update_progress.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

/// 提示条的语义色：品牌蓝 / 危险红
enum _BannerTone { brand, danger }

/// 首页顶部提示条：安装 / 更新 / 系统错误。
///
/// 旧首页 `buildHelpCards` 里的这些提示在 UU 布局下没有承载位置，
/// 绿色版用户会看不到安装入口、有新版也收不到提示。这里按同样的判定
/// 重建一条轻量横幅，条件不满足时高度为 0。
class UuTipBanner extends StatefulWidget {
  const UuTipBanner({Key? key}) : super(key: key);

  @override
  State<UuTipBanner> createState() => _UuTipBannerState();
}

/// 预设密码安全告警。
///
/// 旧首页在左侧栏顶部用一条黄底红字横幅提示，UU 布局没有左侧栏了，
/// 这里按同样条件（内置选项 + isPresetPassword）重建，样式换成主题色。
class UuPresetPasswordWarning extends StatefulWidget {
  const UuPresetPasswordWarning({Key? key}) : super(key: key);

  @override
  State<UuPresetPasswordWarning> createState() =>
      _UuPresetPasswordWarningState();
}

class _UuPresetPasswordWarningState extends State<UuPresetPasswordWarning> {
  bool _show = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    if (bind.mainGetBuildinOption(key: kOptionRemovePresetPasswordWarning) !=
        'N') {
      return;
    }
    final isPreset = await bind.isPresetPassword();
    if (mounted && isPreset) setState(() => _show = true);
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) return const SizedBox.shrink();
    final p = UuPalette.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: p.warning.withOpacity(0.10),
        borderRadius: UuTheme.borderRadiusContainer,
        border: Border.all(color: p.warning.withOpacity(0.32)),
      ),
      child: Row(
        children: [
          Icon(Icons.shield_outlined, size: 16, color: p.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${translate("Security Alert")}：'
              '${translate("preset_password_warning")}',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: p.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

class _UuTipBannerState extends State<UuTipBanner> {
  /// 用户点过“稍后”后本次运行内不再提示更新
  bool _updateDismissed = false;
  String _systemError = '';

  @override
  void initState() {
    super.initState();
    _loadError();
  }

  Future<void> _loadError() async {
    final err = await bind.mainGetError();
    if (mounted && err != _systemError) {
      setState(() => _systemError = err);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 用户明确关掉帮助卡片时，整条不显示（和旧首页同一开关）
    if (bind.mainGetBuildinOption(key: kOptionHideHelpCards) == 'Y') {
      return const SizedBox.shrink();
    }
    return Obx(() {
      final banner = _pickBanner(stateGlobal.updateUrl.value);
      if (banner == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
        child: banner,
      );
    });
  }

  Widget? _pickBanner(String updateUrl) {
    // 1. 系统错误优先级最高
    if (_systemError.isNotEmpty) {
      return _banner(
        icon: Icons.error_outline,
        tone: _BannerTone.danger,
        text: _systemError,
      );
    }
    // 2. 有新版本
    if (!_updateDismissed &&
        !bind.isCustomClient() &&
        updateUrl.isNotEmpty &&
        bind.mainUriPrefixSync().contains('rustdesk')) {
      final isToUpdate = (isWindows || isMacOS) && bind.mainIsInstalled();
      return _banner(
        icon: Icons.system_update_alt,
        tone: _BannerTone.brand,
        text:
            '${translate("new-version-of-{${bind.mainGetAppNameSync()}}-tip")} (${bind.mainGetNewVersion()})',
        actionText: translate(isToUpdate ? 'Update' : 'Download'),
        onAction: () {
          if (isToUpdate) {
            handleUpdate(updateUrl);
          } else {
            launchUrl(Uri.parse('https://rustdesk.com/download'));
          }
        },
        onClose: () => setState(() => _updateDismissed = true),
      );
    }
    // 3. 未安装（绿色版）
    if (isWindows && !bind.isDisableInstallation() && !bind.mainIsInstalled()) {
      return _banner(
        icon: Icons.download_for_offline_outlined,
        tone: _BannerTone.brand,
        text: translate('install_tip'),
        actionText: translate('Install'),
        onAction: () => bind.mainGotoInstall(),
      );
    }
    return null;
  }

  Widget _banner({
    required IconData icon,
    required _BannerTone tone,
    required String text,
    String? actionText,
    VoidCallback? onAction,
    VoidCallback? onClose,
  }) {
    return Builder(builder: (context) {
      final p = UuPalette.of(context);
      // 按语义取色，深浅主题各自正确，不依赖浅色调色板
      final c = tone == _BannerTone.danger ? p.danger : p.brand;
      return Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        decoration: BoxDecoration(
          color: c.withOpacity(0.08),
          borderRadius: UuTheme.borderRadiusContainer,
          border: Border.all(color: c.withOpacity(0.24)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: c),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: p.textPrimary),
              ),
            ),
            if (actionText != null && onAction != null)
              TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(
                  foregroundColor: c,
                  minimumSize: const Size(0, 28),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(actionText, style: const TextStyle(fontSize: 13)),
              ),
            if (onClose != null)
              InkWell(
                onTap: onClose,
                borderRadius: BorderRadius.circular(3),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(Icons.close, size: 14, color: p.textTertiary),
                ),
              ),
          ],
        ),
      );
    });
  }
}

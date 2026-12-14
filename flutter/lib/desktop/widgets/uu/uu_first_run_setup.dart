import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/uu_theme.dart';
import 'package:flutter_hbb/desktop/widgets/uu/uu_controls.dart';
import 'package:flutter_hbb/desktop/widgets/uu/uu_input.dart';
import 'package:flutter_hbb/models/platform_model.dart';

/// 首次运行引导是否已经完成/跳过（本地选项，只有显式写 'Y' 才算完成）。
///
/// 不用 mainGetLocalBoolOptionSync：option2bool 对空值返回 true，
/// 那样第一次启动会被误判成“已完成”，弹窗永远不出现。
const String kFirstRunSetupDone = 'first-run-setup-done';

/// 首次安装后的服务器配置引导。
///
/// 只在主窗口、非被控端、且从未配置过服务器时弹一次；
/// 完成或点「跳过」都会写标记，之后不再打扰，设置页仍可随时修改。
Future<void> maybeShowFirstRunSetup(BuildContext context) async {
  if (!isDesktop || isWeb) return;
  if (bind.isIncomingOnly()) return;
  if (bind.mainGetLocalOption(key: kFirstRunSetupDone) == 'Y') return;

  // 老用户升级：已经配过自定义服务器，就别再弹引导
  try {
    final hasIdServer =
        bind.mainGetOptionSync(key: 'custom-rendezvous-server').isNotEmpty;
    final hasApiServer =
        bind.mainGetOptionSync(key: 'api-server').isNotEmpty;
    if (hasIdServer || hasApiServer) {
      await mainSetLocalBoolOption(kFirstRunSetupDone, true);
      return;
    }
  } catch (e) {
    debugPrint('first run setup: read server options failed: $e');
  }

  if (!context.mounted) return;
  await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _FirstRunSetupDialog(),
  );
}

class _FirstRunSetupDialog extends StatefulWidget {
  const _FirstRunSetupDialog({Key? key}) : super(key: key);

  @override
  State<_FirstRunSetupDialog> createState() => _FirstRunSetupDialogState();
}

class _FirstRunSetupDialogState extends State<_FirstRunSetupDialog> {
  final _idCtrl = TextEditingController();
  final _relayCtrl = TextEditingController();
  final _apiCtrl = TextEditingController();
  final _keyCtrl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _idCtrl.dispose();
    _relayCtrl.dispose();
    _apiCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  /// 和设置页一致：只填域名时补 https://
  String _normalizeApi(String v) {
    v = v.trim();
    if (v.isEmpty) return v;
    if (v.startsWith('http://') || v.startsWith('https://')) return v;
    return 'https://$v';
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await setServerConfig(
        null,
        null,
        ServerConfig(
          idServer: _idCtrl.text.trim(),
          relayServer: _relayCtrl.text.trim(),
          apiServer: _normalizeApi(_apiCtrl.text),
          key: _keyCtrl.text.trim(),
        ),
      );
      await mainSetLocalBoolOption(kFirstRunSetupDone, true);
      if (mounted) Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _skip() async {
    await mainSetLocalBoolOption(kFirstRunSetupDone, true);
    if (mounted) Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final p = UuPalette.of(context);
    return AlertDialog(
      backgroundColor: p.panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.borderLight),
      ),
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
      actionsPadding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
      title: Row(
        children: [
          Icon(Icons.dns_outlined, size: 20, color: p.brand),
          const SizedBox(width: 10),
          Text(
            translate('Server setup'),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: p.textPrimary,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              translate('first-run-server-setup-tip'),
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: p.textTertiary,
              ),
            ),
            const SizedBox(height: 18),
            _field(translate('ID Server'), _idCtrl,
                hint: 'id.example.com'),
            _field(translate('Relay Server'), _relayCtrl,
                hint: 'relay.example.com'),
            _field(translate('API Server'), _apiCtrl,
                hint: 'https://api.example.com'),
            _field('Key', _keyCtrl, hint: ''),
            const SizedBox(height: 2),
            Text(
              translate('first-run-setup-skip-tip'),
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: p.textTertiary,
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
      actions: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            UuGhostButton(
              label: translate('Skip'),
              onPressed: _saving ? null : _skip,
            ),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            UuPrimaryButton(
              label: translate('Save'),
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
      ],
    );
  }

  Widget _field(String label, TextEditingController controller,
      {String? hint}) {
    final p = UuPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 12, color: p.textSecondary),
          ),
          const SizedBox(height: 6),
          UuTextField(
            controller: controller,
            height: 38,
            fontSize: 13,
            hintText: hint,
          ),
        ],
      ),
    );
  }
}

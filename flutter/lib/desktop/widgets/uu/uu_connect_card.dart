import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/common/uu_theme.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

/// UU 风格连接卡片：输入对方 ID 发起连接。
///
/// 连接逻辑完全复用 `common.dart` 里的 [connect]，
/// 不新增任何 FFI 调用，保证和旧界面行为一致。
class UuConnectCard extends StatefulWidget {
  const UuConnectCard({Key? key}) : super(key: key);

  @override
  State<UuConnectCard> createState() => _UuConnectCardState();
}

class _UuConnectCardState extends State<UuConnectCard> {
  final _idController = IDTextEditingController();
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    // 挂到 Get 上，`connect()` 内部会通过 Get.find 回填格式化后的 ID
    if (!Get.isRegistered<IDTextEditingController>()) {
      Get.put<IDTextEditingController>(_idController);
    }
    if (_idController.text.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final lastRemoteId = await bind.mainGetLastRemoteId();
        if (mounted && lastRemoteId != _idController.id) {
          setState(() => _idController.id = lastRemoteId);
        }
      });
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    if (Get.isRegistered<IDTextEditingController>() &&
        identical(Get.find<IDTextEditingController>(), _idController)) {
      Get.delete<IDTextEditingController>();
    }
    _idController.dispose();
    super.dispose();
  }

  void _connect(
      {bool isFileTransfer = false,
      bool isViewCamera = false,
      bool isTerminal = false}) {
    final id = _idController.id;
    if (id.isEmpty) {
      showToast(translate('Please enter the remote ID'));
      return;
    }
    connect(context, id,
        isFileTransfer: isFileTransfer,
        isViewCamera: isViewCamera,
        isTerminal: isTerminal);
  }

  @override
  Widget build(BuildContext context) {
    final p = UuPalette.of(context);
    return LayoutBuilder(builder: (context, constraints) {
      // 窗口窄的时候（侧栏占掉 220）把按钮折到下一行，避免溢出
      final narrow = constraints.maxWidth < 560;
      final inputRow = narrow
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildIdField(context),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: _primaryButton(context)),
                    const SizedBox(width: 8),
                    _moreButton(context),
                  ],
                ),
              ],
            )
          : Row(
              children: [
                Expanded(child: _buildIdField(context)),
                const SizedBox(width: 10),
                _primaryButton(context),
                const SizedBox(width: 8),
                _moreButton(context),
              ],
            );
      return Container(
        constraints: const BoxConstraints(maxWidth: 720),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        decoration: BoxDecoration(
          color: p.panel,
          borderRadius: UuTheme.borderRadiusContainer,
          border: Border.all(color: p.borderLight),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '控制远程设备',
              style: TextStyle(
                fontSize: UuTheme.fontTitle,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '输入对方 ID 即可发起远程连接',
              style: TextStyle(
                fontSize: UuTheme.fontCaption,
                color: p.textSecondary,
              ),
            ),
            const SizedBox(height: 14),
            inputRow,
          ],
        ),
      );
    });
  }

  Widget _buildIdField(BuildContext context) {
    final p = UuPalette.of(context);
    return SizedBox(
      height: 44,
      child: TextField(
        controller: _idController,
        focusNode: _focusNode,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: TextInputType.visiblePassword,
        maxLines: 1,
        inputFormatters: [IDTextInputFormatter()],
        style: TextStyle(fontSize: UuTheme.fontBody, color: p.textPrimary),
        cursorColor: p.brand,
        decoration: InputDecoration(
          hintText: '输入对方 ID',
          prefixIcon: Icon(Icons.computer_outlined,
              size: 18, color: p.textTertiary),
          prefixIconConstraints: const BoxConstraints(minWidth: 38),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        ),
        onSubmitted: (_) => _connect(),
      ).workaroundFreezeLinuxMint(),
    );
  }

  Widget _primaryButton(BuildContext context) {
    final p = UuPalette.of(context);
    return SizedBox(
      height: 44,
      width: 96,
      child: ElevatedButton(
        onPressed: _connect,
        style: ElevatedButton.styleFrom(
          backgroundColor: p.brand,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: EdgeInsets.zero,
          shape:
              RoundedRectangleBorder(borderRadius: UuTheme.borderRadiusButton),
        ),
        child: Text(translate('Connect'),
            style: const TextStyle(fontSize: UuTheme.fontBody)),
      ),
    );
  }

  Widget _moreButton(BuildContext context) {
    final p = UuPalette.of(context);
    return Container(
      height: 44,
      width: 44,
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: UuTheme.borderRadiusButton,
        border: Border.all(color: p.border),
      ),
      child: PopupMenuButton<String>(
        tooltip: translate('More'),
        padding: EdgeInsets.zero,
        icon: Icon(Icons.more_horiz, size: 18, color: p.textSecondary),
        position: PopupMenuPosition.under,
        onSelected: (v) {
          if (v == 'file') {
            _connect(isFileTransfer: true);
          } else if (v == 'camera') {
            _connect(isViewCamera: true);
          } else if (v == 'terminal') {
            _connect(isTerminal: true);
          }
        },
        itemBuilder: (context) => [
          PopupMenuItem(
              value: 'file',
              height: 36,
              child: Text(translate('Transfer file'),
                  style: const TextStyle(fontSize: UuTheme.fontBody))),
          PopupMenuItem(
              value: 'camera',
              height: 36,
              child: Text(translate('View camera'),
                  style: const TextStyle(fontSize: UuTheme.fontBody))),
          PopupMenuItem(
              value: 'terminal',
              height: 36,
              child: Text('${translate('Terminal')} (beta)',
                  style: const TextStyle(fontSize: UuTheme.fontBody))),
        ],
      ),
    );
  }
}

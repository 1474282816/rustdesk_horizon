import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/uu_theme.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_hbb/desktop/widgets/uu/uu_status_bar.dart';
import 'package:flutter_hbb/desktop/widgets/uu/uu_i18n.dart';
import 'package:flutter_hbb/desktop/widgets/update_progress.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/server_model.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

/// 侧栏导航项
class UuNavItem {
  final IconData icon;
  final String label;
  final int? badge;

  /// 外部业务用的索引（首页对应 PeerTabIndex，设置页对应 tabKeys 下标），
  /// 点击时原样回传
  final int index;

  const UuNavItem({
    required this.icon,
    required this.label,
    this.badge,
    this.index = -1,
  });
}

/// UU 风格左侧栏：本机信息卡 + 导航列表。
///
/// 只做表现层，数据全部来自现有的 `gFFI.serverModel`，
/// 操作按钮也直接调原有 FFI 接口，不新增业务逻辑。
class UuSidebar extends StatelessWidget {
  final List<UuNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback? onSettings;

  /// 设置页模式下底部不再显示“设置”入口
  const UuSidebar({
    Key? key,
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    this.onSettings,
  }) : super(key: key);

  static const double width = 220;

  @override
  Widget build(BuildContext context) {
    final p = UuPalette.of(context);
    return Container(
      width: width,
      color: p.sidebarBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),
          // 仅出站客户端不显示本机 ID/密码（和旧首页 buildLeftPane 一致）
          if (!bind.isOutgoingOnly())
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: UuLocalInfoCard(),
            ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              itemCount: items.length,
              itemBuilder: (context, i) =>
                  // 按 item.index 高亮，不能用列表下标（列表里可能插了“返回首页”）
                  _navItem(context, items[i], items[i].index == selectedIndex),
            ),
          ),
          // 更新下载进度就挂在菜单底部，不挡内容区
          Obx(() {
            final info = updateDownloadRx.value;
            if (info == null) return const SizedBox.shrink();
            return UpdateSidebarCard(
              key: ValueKey('update-${info.downloadUrl}'),
              info: info,
            );
          }),
          if (onSettings != null) _settingsItem(context),
          const UuStatusBar(),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _navItem(BuildContext context, UuNavItem item, bool selected) {
    final p = UuPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? p.brandLight : Colors.transparent,
        borderRadius: UuTheme.borderRadiusButton,
        child: InkWell(
          borderRadius: UuTheme.borderRadiusButton,
          hoverColor: p.hoverBg,
          // index 默认 -1 才回退到列表位置；“返回首页”用的是 -2
          onTap: () =>
              onSelect(item.index != -1 ? item.index : items.indexOf(item)),
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                Icon(
                  item.icon,
                  size: 18,
                  color: selected ? p.brand : p.textSecondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: UuTheme.fontBody,
                      color: selected ? p.brand : p.textPrimary,
                      fontWeight:
                          selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
                if (item.badge != null && item.badge! > 0)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: p.brand,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      '${item.badge}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        height: 1.4,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _settingsItem(BuildContext context) {
    final p = UuPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        children: [
          Divider(height: 1, thickness: 1, color: p.borderLight),
          const SizedBox(height: 4),
          Material(
            color: Colors.transparent,
            borderRadius: UuTheme.borderRadiusButton,
            child: InkWell(
              borderRadius: UuTheme.borderRadiusButton,
              hoverColor: p.hoverBg,
              onTap: onSettings,
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Icon(Icons.settings_outlined,
                        size: 18, color: p.textSecondary),
                    const SizedBox(width: 10),
                    Text(
                      uuT('Settings', '设置'),
                      style: TextStyle(
                          fontSize: UuTheme.fontBody, color: p.textPrimary),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 本机信息卡：ID + 一次性密码。
class UuLocalInfoCard extends StatelessWidget {
  const UuLocalInfoCard({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final p = UuPalette.of(context);
    return ChangeNotifierProvider.value(
      value: gFFI.serverModel,
      child: Consumer<ServerModel>(
        builder: (context, model, _) => Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: p.panel,
            borderRadius: UuTheme.borderRadiusContainer,
            border: Border.all(color: p.borderLight),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label(context, uuT('ID', '本机 ID')),
              InkWell(
                onDoubleTap: () {
                  Clipboard.setData(ClipboardData(text: model.serverId.text));
                  showToast(translate('Copied'));
                },
                child: Text(
                  model.serverId.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _label(context, uuT('One-time Password', '一次性密码')),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onDoubleTap: () {
                        Clipboard.setData(
                            ClipboardData(text: model.serverPasswd.text));
                        showToast(translate('Copied'));
                      },
                      child: Text(
                        model.serverPasswd.text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  _iconBtn(
                    context,
                    Icons.content_copy_rounded,
                    uuT('Copy ID and password', '复制访问码和密码'),
                    () {
                      // 纯数字 ID + 空格 + 密码：对方「一键粘贴」直接解析，
                      // 手抄也不容易看错
                      final text =
                          '${model.serverId.text.replaceAll(' ', '')} ${model.serverPasswd.text}';
                      Clipboard.setData(ClipboardData(text: text));
                      showToast(uuT('Copied', '已复制'));
                    },
                  ),
                  _iconBtn(
                    context,
                    Icons.refresh,
                    translate('Refresh Password'),
                    () => bind.mainUpdateTemporaryPassword(),
                  ),
                  _iconBtn(
                    context,
                    Icons.edit_outlined,
                    translate('Change Password'),
                    () => DesktopSettingPage.switch2page(SettingsTabKey.safety),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(BuildContext context, String text) {
    final p = UuPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Text(
        text,
        style: TextStyle(
          fontSize: UuTheme.fontCaption,
          color: p.textSecondary,
        ),
      ),
    );
  }

  Widget _iconBtn(
      BuildContext context, IconData icon, String tip, VoidCallback onTap) {
    final p = UuPalette.of(context);
    return Tooltip(
      message: tip,
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(icon, size: 16, color: p.textTertiary),
        ),
      ),
    );
  }
}

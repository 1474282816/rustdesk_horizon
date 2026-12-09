import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/uu_theme.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_hbb/models/server_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:provider/provider.dart';

/// 侧栏导航项
class UuNavItem {
  final IconData icon;
  final String label;
  final int? badge;
  /// 外部业务用的索引（本项目里对应 PeerTabIndex），点击时原样回传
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

  /// 底部单独一项（设置），和上面导航分开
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
    return Container(
      width: width,
      color: UuTheme.sidebarBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: UuLocalInfoCard(),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              itemCount: items.length,
              itemBuilder: (context, i) => _navItem(items[i], i == selectedIndex),
            ),
          ),
          if (onSettings != null) _settingsItem(),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _navItem(UuNavItem item, bool selected) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? UuTheme.brandLight : Colors.transparent,
        borderRadius: UuTheme.borderRadiusButton,
        child: InkWell(
          borderRadius: UuTheme.borderRadiusButton,
          hoverColor: UuTheme.hoverBg,
          onTap: () => onSelect(item.index >= 0 ? item.index : items.indexOf(item)),
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                Icon(
                  item.icon,
                  size: 18,
                  color: selected ? UuTheme.brand : UuTheme.textSecondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: UuTheme.fontBody,
                      color: selected ? UuTheme.brand : UuTheme.textPrimary,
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
                      color: UuTheme.brand,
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

  Widget _settingsItem() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        children: [
          const Divider(height: 1, thickness: 1, color: UuTheme.borderLight),
          const SizedBox(height: 4),
          Material(
            color: Colors.transparent,
            borderRadius: UuTheme.borderRadiusButton,
            child: InkWell(
              borderRadius: UuTheme.borderRadiusButton,
              hoverColor: UuTheme.hoverBg,
              onTap: onSettings,
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: const Row(
                  children: [
                    Icon(Icons.settings_outlined,
                        size: 18, color: UuTheme.textSecondary),
                    SizedBox(width: 10),
                    Text(
                      '设置',
                      style: TextStyle(
                          fontSize: UuTheme.fontBody,
                          color: UuTheme.textPrimary),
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
    return ChangeNotifierProvider.value(
      value: gFFI.serverModel,
      child: Consumer<ServerModel>(
        builder: (context, model, _) => Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: UuTheme.panel,
            borderRadius: UuTheme.borderRadiusContainer,
            border: Border.all(color: UuTheme.borderLight),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label('本机 ID'),
              InkWell(
                onDoubleTap: () {
                  Clipboard.setData(ClipboardData(text: model.serverId.text));
                  showToast(translate('Copied'));
                },
                child: Text(
                  model.serverId.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: UuTheme.textPrimary,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _label('一次性密码'),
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
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: UuTheme.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  _iconBtn(
                    Icons.refresh,
                    translate('Refresh Password'),
                    () => bind.mainUpdateTemporaryPassword(),
                  ),
                  _iconBtn(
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

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: UuTheme.fontCaption,
            color: UuTheme.textSecondary,
          ),
        ),
      );

  Widget _iconBtn(IconData icon, String tip, VoidCallback onTap) => Tooltip(
        message: tip,
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(icon, size: 16, color: UuTheme.textTertiary),
          ),
        ),
      );
}

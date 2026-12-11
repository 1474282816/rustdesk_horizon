import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/uu_theme.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/desktop_home_page.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_hbb/desktop/pages/desktop_tab_page.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/desktop/widgets/uu/uu_connect_card.dart';
import 'package:flutter_hbb/desktop/widgets/uu/uu_input.dart';
import 'package:flutter_hbb/desktop/widgets/uu/uu_peer_grid.dart';
import 'package:flutter_hbb/desktop/widgets/uu/uu_sidebar.dart';
import 'package:flutter_hbb/desktop/widgets/uu/uu_tip_banner.dart';
import 'package:flutter_hbb/desktop/widgets/uu/uu_i18n.dart';
import 'package:flutter_hbb/desktop/widgets/uu/uu_first_run_setup.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/ab_model.dart';
import 'package:flutter_hbb/models/peer_tab_model.dart';
import 'package:get/get.dart';

/// UU 布局外壳：左侧导航 + 右侧页面区。
///
/// 页面区仍然是 `DesktopTab` 原本的 PageView，所以打开设置、切换会话
/// 等行为完全不变，这里只负责外观。
class UuShell extends StatefulWidget {
  final Widget pageView;
  final DesktopTabController controller;

  const UuShell({
    Key? key,
    required this.pageView,
    required this.controller,
  }) : super(key: key);

  @override
  State<UuShell> createState() => _UuShellState();
}

class _UuShellState extends State<UuShell> {
  /// 设置页里侧栏的“返回首页”
  static const int _kBackIndex = -2;

  int _navIndex = 0;

  @override
  void initState() {
    super.initState();
    _navIndex = gFFI.peerTabModel.currentTab;
  }

  /// 首页导航项：只在 PeerTabModel 启用的面板里生成
  List<UuNavItem> _homeNavItems() {
    final model = gFFI.peerTabModel;
    final items = <UuNavItem>[];
    for (var i = 0; i < PeerTabModel.maxTabCount; i++) {
      if (i >= model.isEnabled.length || !model.isEnabled[i]) continue;
      items.add(UuNavItem(
        icon: model.tabIcon(i),
        label: model.tabTooltip(i),
        index: i,
      ));
    }
    return items;
  }

  /// 设置页导航项：直接映射 DesktopSettingPage.tabKeys
  List<UuNavItem> _settingsNavItems() {
    final items = <UuNavItem>[
      UuNavItem(
        icon: Icons.arrow_back_rounded,
        // 不能用上游的 'Back'（它的中文是“回退”，语义不对）
        label: '返回首页',
        index: _kBackIndex,
      ),
    ];
    final keys = DesktopSettingPage.tabKeys;
    for (var i = 0; i < keys.length; i++) {
      items.add(UuNavItem(
        icon: _settingsIcon(keys[i]),
        label: _settingsLabel(keys[i]),
        index: i,
      ));
    }
    return items;
  }

  static IconData _settingsIcon(SettingsTabKey key) {
    switch (key) {
      case SettingsTabKey.general:
        return Icons.tune;
      case SettingsTabKey.safety:
        return Icons.shield_outlined;
      case SettingsTabKey.network:
        return Icons.lan_outlined;
      case SettingsTabKey.display:
        return Icons.desktop_windows_outlined;
      case SettingsTabKey.plugin:
        return Icons.extension_outlined;
      case SettingsTabKey.account:
        return Icons.person_outline;
      case SettingsTabKey.printer:
        return Icons.print_outlined;
      case SettingsTabKey.about:
        return Icons.info_outline;
    }
  }

  static String _settingsLabel(SettingsTabKey key) {
    switch (key) {
      case SettingsTabKey.general:
        return uuT('General', '常规');
      case SettingsTabKey.safety:
        return uuT('Security', '安全');
      case SettingsTabKey.network:
        return uuT('Network', '网络');
      case SettingsTabKey.display:
        return uuT('Display', '显示');
      case SettingsTabKey.plugin:
        return uuT('Plugin', '插件');
      case SettingsTabKey.account:
        return uuT('Account', '账户');
      case SettingsTabKey.printer:
        return uuT('Printer', '打印机');
      case SettingsTabKey.about:
        return uuT('About', '关于');
    }
  }

  void _onHomeNav(int index) {
    setState(() => _navIndex = index);
    gFFI.peerTabModel.setCurrentTab(index);
    widget.controller.jumpToByKey(kTabLabelHomePage);
  }

  void _onSettingsNav(int index) {
    if (index == _kBackIndex) {
      widget.controller.jumpToByKey(kTabLabelHomePage);
      return;
    }
    final keys = DesktopSettingPage.tabKeys;
    if (index >= 0 && index < keys.length) {
      DesktopSettingPage.switch2page(keys[index]);
    }
  }

  void _openSettings() {
    // 禁用设置或禁用账号的构建里不提供入口（和旧界面的 tail 判断一致）
    if (bind.isDisableSettings()) return;
    DesktopTabPage.onAddSetting();
  }

  /// 当前选中的 tab 是不是首页
  bool _isHomeSelected() {
    final state = widget.controller.state.value;
    final tabs = state.tabs;
    if (state.selected < 0 || state.selected >= tabs.length) return true;
    return tabs[state.selected].key == kTabLabelHomePage;
  }

  @override
  Widget build(BuildContext context) {
    final p = UuPalette.of(context);
    return Obx(() {
      final isHome = _isHomeSelected();
      // 设置页高亮：当前选中的分页在 tabKeys 里的下标
      int settingsSelected = -1;
      if (!isHome) {
        final rx = DesktopSettingPage.currentTabRx;
        if (rx != null) {
          settingsSelected = DesktopSettingPage.tabKeys.indexOf(rx.value);
        }
      }
      return Row(
        children: [
          UuSidebar(
            items: isHome ? _homeNavItems() : _settingsNavItems(),
            selectedIndex: isHome ? _navIndex : settingsSelected,
            onSelect: isHome ? _onHomeNav : _onSettingsNav,
            // 禁用设置时整个入口都不显示
            onSettings: isHome && !bind.isDisableSettings() ? _openSettings : null,
          ),
          Container(width: 1, color: p.borderLight),
          Expanded(
            child: ColoredBox(
              color: p.windowBg,
              child: widget.pageView,
            ),
          ),
        ],
      );
    });
  }
}

/// UU 首页：连接卡片 + 设备网格。
///
/// 设备数据仍然来自各 Peers 模型（最近/收藏/局域网/地址簿/分组），
/// 只把卡片换成了 UU 外观。
class UuHomePage extends StatefulWidget {
  const UuHomePage({Key? key}) : super(key: key);

  @override
  State<UuHomePage> createState() => _UuHomePageState();
}

class _UuHomePageState extends State<UuHomePage>
    with AutomaticKeepAliveClientMixin {
  final _searchController = TextEditingController();

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    // 首次安装后弹一次服务器配置引导
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) maybeShowFirstRunSetup(context);
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _refresh(PeerTabIndex tab) {
    switch (tab) {
      case PeerTabIndex.recent:
        bind.mainLoadRecentPeers();
        break;
      case PeerTabIndex.fav:
        bind.mainLoadFavPeers();
        break;
      case PeerTabIndex.lan:
        bind.mainLoadLanPeers();
        bind.mainDiscover();
        break;
      case PeerTabIndex.ab:
        gFFI.abModel.pullAb(force: ForcePullAb.listAndCurrent, quiet: false);
        break;
      case PeerTabIndex.group:
        gFFI.groupModel.pull(force: true);
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Stack(
      children: [
        // 常驻一个只跑副作用、不渲染的旧首页：它负责注册 stop-service 的
        // RxBool、主窗口的跨窗口消息处理器（连接请求、托盘唤回等），
        // 以及 ID/服务状态轮询。
        const Offstage(
          offstage: true,
          child: DesktopHomePage(sideEffectsOnly: true),
        ),
        AnimatedBuilder(
          animation: gFFI.peerTabModel,
          builder: (context, _) {
            final tabIndex = gFFI.peerTabModel.currentTab.clamp(0, 4);
            final tab = PeerTabIndex.values[tabIndex];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 安装 / 更新 / 系统错误提示（旧首页有，这里不能丢）
                const UuTipBanner(),
                // 预设密码安全告警（自定义客户端常见，旧首页在左侧栏顶部）
                const Padding(
                  padding: EdgeInsets.fromLTRB(24, 12, 24, 0),
                  child: UuPresetPasswordWarning(),
                ),
                // 内容区统一限宽居中：连接卡、面板标题、搜索框、设备网格
                // 全部落在同一条 1100 宽的中心带上，左右边距一致。
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1100),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Padding(
                            padding: EdgeInsets.fromLTRB(24, 20, 24, 0),
                            child: UuConnectCard(),
                          ),
                          _buildToolbar(context, tab),
                          Expanded(
                            child: UuPeerGrid(
                              key: ValueKey('uu-grid-${tab.index}'),
                              tab: tab,
                              searchText: _searchController.text,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildToolbar(BuildContext context, PeerTabIndex tab) {
    final p = UuPalette.of(context);
    final title = translate(PeerTabModel.tabNames[tab.index]);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 10),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: UuTheme.fontTitle,
              fontWeight: FontWeight.w600,
              color: p.textPrimary,
            ),
          ),
          const Spacer(),
          _searchBox(p),
          const SizedBox(width: 6),
          Tooltip(
            message: translate('Refresh'),
            child: InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: () => _refresh(tab),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(Icons.refresh, size: 18, color: p.textSecondary),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _searchBox(UuPalette p) {
    // 原来这里是「带边框的 Container 里再塞一个 TextField」，而 TextField
    // 又继承了全局 inputDecorationTheme 的 filled + OutlineInputBorder，
    // 于是出现外框 + 内框双层边框，聚焦时内框还会变蓝。
    // UuTextField 把边框收到外层容器、内部 border 全置空，只有一层。
    return SizedBox(
      width: 220,
      child: UuTextField(
        controller: _searchController,
        height: 32,
        fontSize: 13,
        onChanged: (_) => setState(() {}),
        hintText: uuT('Search', '搜索设备'),
        prefix: Icon(Icons.search, size: 14, color: p.textPlaceholder),
        suffix: _searchController.text.isEmpty
            ? null
            : InkWell(
                onTap: () => setState(_searchController.clear),
                borderRadius: BorderRadius.circular(9),
                child: Icon(Icons.close, size: 13, color: p.textTertiary),
              ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/uu_theme.dart';
import 'package:flutter_hbb/common/widgets/peer_tab_page.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/desktop_tab_page.dart';
import 'package:flutter_hbb/desktop/pages/desktop_home_page.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/desktop/widgets/uu/uu_connect_card.dart';
import 'package:flutter_hbb/desktop/widgets/uu/uu_sidebar.dart';
import 'package:flutter_hbb/models/ab_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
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
  /// 设置页里侧栏只保留“返回首页”
  static const int _kBackIndex = -2;

  int _navIndex = 0;

  @override
  void initState() {
    super.initState();
    _navIndex = gFFI.peerTabModel.currentTab;
  }

  /// 导航项：只在 PeerTabModel 启用的面板里生成
  List<UuNavItem> _navItems() {
    final model = gFFI.peerTabModel;
    final items = <UuNavItem>[];
    void add(int index, IconData icon, String label) {
      if (index >= 0 && index < model.isEnabled.length && model.isEnabled[index]) {
        items.add(UuNavItem(icon: icon, label: label, index: index));
      }
    }

    add(0, Icons.history, translate('Recent sessions'));
    add(1, Icons.star_border_rounded, translate('Favorites'));
    add(2, Icons.explore_outlined, translate('Discovered'));
    add(3, Icons.contacts_outlined, translate('Address book'));
    add(4, Icons.folder_outlined, translate('Accessible devices'));
    return items;
  }

  void _onNav(int index) {
    if (index == _kBackIndex) {
      widget.controller.jumpToByKey(kTabLabelHomePage);
      return;
    }
    setState(() => _navIndex = index);
    gFFI.peerTabModel.setCurrentTab(index);
    // 切回首页 tab
    widget.controller.jumpToByKey(kTabLabelHomePage);
    // 各面板的首次加载逻辑参考 PeerTabPage.handleTabSelection
    switch (index) {
      case 0:
        bind.mainLoadRecentPeers();
        break;
      case 1:
        bind.mainLoadFavPeers();
        break;
      case 2:
        bind.mainLoadLanPeers();
        break;
      case 3:
        gFFI.abModel.pullAb(force: ForcePullAb.listAndCurrent, quiet: false);
        break;
      case 4:
        gFFI.groupModel.pull(force: true);
        break;
    }
  }

  void _openSettings() {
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
    return Obx(() {
      final isHome = _isHomeSelected();
      return Row(
        children: [
          UuSidebar(
            // 设置页自带左侧导航，这里只留一个返回入口，避免两套导航并排
            items: isHome
                ? _navItems()
                : const [
                    UuNavItem(
                      icon: Icons.arrow_back_rounded,
                      label: '返回首页',
                      index: _kBackIndex,
                    ),
                  ],
            selectedIndex: isHome ? _navIndex : -1,
            onSelect: _onNav,
            onSettings: isHome ? _openSettings : null,
          ),
          Container(width: 1, color: UuTheme.borderLight),
          Expanded(
            child: ColoredBox(
              color: UuTheme.windowBg,
              child: widget.pageView,
            ),
          ),
        ],
      );
    });
  }
}

/// UU 首页：连接卡片 + 设备面板。
///
/// 设备面板直接复用 `PeerTabPage`（搜索、网格、右键菜单、地址簿全都在），
/// 只是把内部那排小图标开关隐藏掉，改由左侧导航切换。
class UuHomePage extends StatefulWidget {
  const UuHomePage({Key? key}) : super(key: key);

  @override
  State<UuHomePage> createState() => _UuHomePageState();
}

class _UuHomePageState extends State<UuHomePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Stack(
      children: [
        // 常驻一个隐藏的旧首页：它负责注册 stop-service 的 RxBool、
        // 以及主窗口的跨窗口消息处理器（连接请求、托盘唤回等）。
        // 不参与绘制，但保留这些副作用，避免功能缺失。
        const Offstage(
          offstage: true,
          child: DesktopHomePage(),
        ),
        Container(
          color: UuTheme.windowBg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 20, 24, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: UuConnectCard(),
                ),
              ),
              const Expanded(child: PeerTabPage(showSwitchBar: false)),
            ],
          ),
        ),
      ],
    );
  }
}

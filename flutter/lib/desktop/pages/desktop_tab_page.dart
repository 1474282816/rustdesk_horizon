import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/desktop_home_page.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/desktop/widgets/uu/uu_shell.dart';
import 'package:flutter_hbb/desktop/widgets/uu/uu_title_bar.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:get/get.dart';
import 'package:window_manager/window_manager.dart';
// import 'package:flutter/services.dart';

import '../../common/shared_state.dart';

class DesktopTabPage extends StatefulWidget {
  const DesktopTabPage({Key? key}) : super(key: key);

  @override
  State<DesktopTabPage> createState() => _DesktopTabPageState();

  /// 是否启用 UU 风格布局（本地选项 uu-layout = N 可关闭）
  static bool isUuLayoutEnabled() {
    if (isMacOS || isWeb || kUseCompatibleUiMode) return false;
    // 被控端只显示本机信息，套侧栏布局没有意义
    if (bind.isIncomingOnly()) return false;
    return bind.mainGetLocalOption(key: kOptionUuLayout) != 'N';
  }

  static void onAddSetting(
      {SettingsTabKey initialPage = SettingsTabKey.general,
      bool? showLeftNav}) {
    try {
      DesktopTabController tabController = Get.find<DesktopTabController>();
      // 先让侧栏拿到「当前分页」，再挂页面，避免设置页刚打开时
      // 左侧一项都没高亮。
      DesktopSettingPage.primeSelectedTab(initialPage);
      tabController.add(TabInfo(
          key: kTabLabelSettingPage,
          label: kTabLabelSettingPage,
          selectedIcon: Icons.build_sharp,
          unselectedIcon: Icons.build_outlined,
          page: DesktopSettingPage(
            key: const ValueKey(kTabLabelSettingPage),
            initialTabkey: initialPage,
            // UU 布局下由主侧栏导航，设置页不再画自己那排导航
            showLeftNav: showLeftNav ?? !isUuLayoutEnabled(),
          )));
    } catch (e) {
      debugPrintStack(label: '$e');
    }
  }
}

class _DesktopTabPageState extends State<DesktopTabPage> {
  final tabController = DesktopTabController(tabType: DesktopTabType.main);

  /// 是否使用 UU 风格布局（可用本地选项 `uu-layout = N` 关闭）
  late final bool useUuLayout = _resolveUuLayout();

  static bool _resolveUuLayout() => DesktopTabPage.isUuLayoutEnabled();

  _DesktopTabPageState() {
    RemoteCountState.init();
    Get.put<DesktopTabController>(tabController);
    tabController.add(TabInfo(
        key: kTabLabelHomePage,
        label: kTabLabelHomePage,
        selectedIcon: Icons.home_sharp,
        unselectedIcon: Icons.home_outlined,
        closable: false,
        page: useUuLayout
            ? const UuHomePage(key: ValueKey(kTabLabelHomePage))
            : DesktopHomePage(
                key: const ValueKey(kTabLabelHomePage),
              )));
    if (bind.isIncomingOnly()) {
      tabController.onSelected = (key) {
        if (key == kTabLabelHomePage) {
          windowManager.setSize(getIncomingOnlyHomeSize());
          setResizable(false);
        } else {
          windowManager.setSize(getIncomingOnlySettingsSize());
          setResizable(true);
        }
      };
    }
  }

  @override
  void initState() {
    super.initState();
    // UU 布局要 220 的侧栏 + 连接卡片，窗口太窄会挤成一团
    if (useUuLayout && !isMacOS) {
      windowManager.setMinimumSize(const Size(900, 560));
    }
    // HardwareKeyboard.instance.addHandler(_handleKeyEvent);
  }

  /*
  bool _handleKeyEvent(KeyEvent event) {
    if (!mouseIn && event is KeyDownEvent) {
      print('key down: ${event.logicalKey}');
      shouldBeBlocked(_block, canBeBlocked);
    }
    return false; // allow it to propagate
  }
  */

  @override
  void dispose() {
    // HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    Get.delete<DesktopTabController>();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tabWidget = Container(
        child: Scaffold(
            // 走主题里的 windowBg（UuTheme.applyTo 已把它设成 scaffoldBackgroundColor），
            // 不能写死 UuTheme.windowBg，否则深色下窗口底色还是浅色
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            body: DesktopTab(
              controller: tabController,
              barBuilder: useUuLayout
                  ? () => UuTitleBar(controller: tabController)
                  : null,
              pageViewBuilder: useUuLayout
                  ? (pageView) => UuShell(
                        pageView: pageView,
                        controller: tabController,
                      )
                  : null,
              tail: Offstage(
                offstage: bind.isIncomingOnly() || bind.isDisableSettings(),
                child: ActionIcon(
                  message: 'Settings',
                  icon: IconFont.menu,
                  onTap: DesktopTabPage.onAddSetting,
                  isClose: false,
                ),
              ),
            )));
    return isMacOS || kUseCompatibleUiMode
        ? tabWidget
        : Obx(
            () => DragToResizeArea(
              resizeEdgeSize: stateGlobal.resizeEdgeSize.value,
              enableResizeEdges: windowManagerEnableResizeEdges,
              child: tabWidget,
            ),
          );
  }
}

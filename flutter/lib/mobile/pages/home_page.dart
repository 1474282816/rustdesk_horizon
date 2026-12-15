import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/mobile/pages/server_page.dart';
import 'package:flutter_hbb/mobile/pages/settings_page.dart';
import 'package:flutter_hbb/web/settings_page.dart';
import 'package:get/get.dart';
import '../../common.dart';
import '../../common/widgets/chat_page.dart';
import '../../desktop/widgets/uu/uu_i18n.dart';
import '../../models/platform_model.dart';
import '../../models/state_model.dart';
import '../widgets/uu_mobile.dart';
import 'connection_page.dart';
import 'my_devices_page.dart';

abstract class PageShape extends Widget {
  final String title = "";
  final Widget icon = Icon(null);
  final List<Widget> appBarActions = [];
}

class HomePage extends StatefulWidget {
  static final homeKey = GlobalKey<HomePageState>();

  HomePage() : super(key: homeKey);

  @override
  HomePageState createState() => HomePageState();
}

class HomePageState extends State<HomePage> {
  var _selectedIndex = 0;
  int get selectedIndex => _selectedIndex;
  final List<PageShape> _pages = [];
  int _chatPageTabIndex = -1;
  bool get isChatPageCurrentTab => isAndroid
      ? _selectedIndex == _chatPageTabIndex
      : false; // change this when ios have chat page

  void refreshPages() {
    setState(() {
      initPages();
    });
  }

  @override
  void initState() {
    super.initState();
    initPages();
  }

  void initPages() {
    _pages.clear();
    _pages.add(const MyDevicesPage());
    if (!bind.isIncomingOnly()) {
      _pages.add(ConnectionPage(
        appBarActions: [],
      ));
    }
    _pages.add(SettingsPage());
  }

  String _uuTitle(PageShape page) {
    if (page is MyDevicesPage) return uuT('Controllable devices', '可控设备');
    if (page is ConnectionPage) return uuT('Remote assistance', '远程协助');
    if (page is SettingsPage) return uuT('Me', '我的');
    return page.title;
  }

  String _uuNavLabel(PageShape page) {
    if (page is MyDevicesPage) return uuT('My devices', '我的设备');
    if (page is ConnectionPage) return uuT('Remote assistance', '远程协助');
    if (page is SettingsPage) return uuT('Me', '我的');
    return page.title;
  }

  IconData _uuIconData(PageShape page) {
    if (page is MyDevicesPage) return Icons.devices_rounded;
    if (page is ConnectionPage) return Icons.screen_share_rounded;
    if (page is SettingsPage) return Icons.person_rounded;
    return Icons.circle_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final currentPage = _pages.elementAt(_selectedIndex);
    final isDark = UuMobileColors.isDark(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: UuMobileColors.bg(context),
        statusBarIconBrightness:
            isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: UuMobileColors.surface(context),
        systemNavigationBarIconBrightness:
            isDark ? Brightness.light : Brightness.dark,
      ),
      child: PopScope(
        canPop: _selectedIndex == 0,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          setState(() {
            _selectedIndex = 0;
          });
        },
        child: Scaffold(
          appBar: AppBar(
            centerTitle: false,
            toolbarHeight: currentPage is SettingsPage ? 0 : 64,
            titleSpacing: 20,
            title: currentPage is SettingsPage
                ? null
                : Text(
                    _uuTitle(currentPage),
                    style: TextStyle(
                      color: UuMobileColors.text(context),
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
            actions: [
              if (currentPage is MyDevicesPage) ...[
                IconButton(
                  tooltip: translate('Messages'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => Scaffold(
                        appBar: AppBar(title: Text(translate('Messages'))),
                        body: ChatPage(type: ChatPageType.mobileMain),
                      ),
                    ),
                  ),
                  icon: unreadTopRightBuilder(gFFI.chatModel.mobileUnreadSum,
                      icon: const Icon(Icons.chat_bubble_outline_rounded)),
                ),
                if (!bind.isOutgoingOnly())
                  IconButton(
                    tooltip: translate('Share screen'),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => Scaffold(
                          appBar:
                              AppBar(title: Text(translate('Share screen'))),
                          body: ServerPage(),
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.monitor_rounded),
                  ),
              ],
              ...currentPage.appBarActions,
            ],
          ),
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              color: UuMobileColors.surface(context),
              border: Border(
                top: BorderSide(color: UuMobileColors.border(context)),
              ),
            ),
            child: SafeArea(
              top: false,
              child: BottomNavigationBar(
                key: navigationBarKey,
                backgroundColor: Colors.transparent,
                elevation: 0,
                items: _pages
                    .map((page) => BottomNavigationBarItem(
                          icon: page is ChatPage
                              ? page.icon
                              : Icon(_uuIconData(page), size: 24),
                          label: _uuNavLabel(page),
                        ))
                    .toList(),
                currentIndex: _selectedIndex,
                type: BottomNavigationBarType.fixed,
                selectedItemColor: UuMobileColors.primary,
                unselectedItemColor: UuMobileColors.textMuted(context),
                onTap: (index) => setState(() {
                  // close chat overlay when go chat page
                  if (_selectedIndex != index) {
                    _selectedIndex = index;
                    if (isChatPageCurrentTab) {
                      gFFI.chatModel.hideChatIconOverlay();
                      gFFI.chatModel.hideChatWindowOverlay();
                      gFFI.chatModel.mobileClearClientUnread(
                          gFFI.chatModel.currentKey.connId);
                    }
                  }
                }),
              ),
            ),
          ),
          body: currentPage,
        )),
    );
  }

  Widget appTitle() {
    final currentUser = gFFI.chatModel.currentUser;
    final currentKey = gFFI.chatModel.currentKey;
    if (isChatPageCurrentTab &&
        currentUser != null &&
        currentKey.peerId.isNotEmpty) {
      final connected =
          gFFI.serverModel.clients.any((e) => e.id == currentKey.connId);
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Tooltip(
            message: currentKey.isOut
                ? translate('Outgoing connection')
                : translate('Incoming connection'),
            child: Icon(
              currentKey.isOut
                  ? Icons.call_made_rounded
                  : Icons.call_received_rounded,
            ),
          ),
          Expanded(
            child: Center(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    "${currentUser.firstName}   ${currentUser.id}",
                  ),
                  if (connected)
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color.fromARGB(255, 133, 246, 199)),
                    ).marginSymmetric(horizontal: 2),
                ],
              ),
            ),
          ),
        ],
      );
    }
    return Text(bind.mainGetAppNameSync());
  }
}

class WebHomePage extends StatelessWidget {
  final connectionPage =
      ConnectionPage(appBarActions: <Widget>[const WebSettingsPage()]);

  @override
  Widget build(BuildContext context) {
    stateGlobal.isInMainPage = true;
    handleUnilink(context);
    return Scaffold(
      // backgroundColor: MyTheme.grayBg,
      appBar: AppBar(
        centerTitle: true,
        title: Text("${bind.mainGetAppNameSync()} (Preview)"),
        actions: connectionPage.appBarActions,
      ),
      body: connectionPage,
    );
  }

  handleUnilink(BuildContext context) {
    if (webInitialLink.isEmpty) {
      return;
    }
    final link = webInitialLink;
    webInitialLink = '';
    final splitter = ["/#/", "/#", "#/", "#"];
    var fakelink = '';
    for (var s in splitter) {
      if (link.contains(s)) {
        var list = link.split(s);
        if (list.length < 2 || list[1].isEmpty) {
          return;
        }
        list.removeAt(0);
        fakelink = "rustdesk://${list.join(s)}";
        break;
      }
    }
    if (fakelink.isEmpty) {
      return;
    }
    final uri = Uri.tryParse(fakelink);
    if (uri == null) {
      return;
    }
    final args = urlLinkToCmdArgs(uri);
    if (args == null || args.isEmpty) {
      return;
    }
    bool isFileTransfer = false;
    bool isViewCamera = false;
    bool isTerminal = false;
    String? id;
    String? password;
    var loginMethod = '';
    for (int i = 0; i < args.length; i++) {
      switch (args[i]) {
        case '--connect':
        case '--play':
          id = args[i + 1];
          i++;
          break;
        case '--file-transfer':
          isFileTransfer = true;
          id = args[i + 1];
          i++;
          break;
        case '--view-camera':
          isViewCamera = true;
          id = args[i + 1];
          i++;
          break;
        case '--terminal':
          isTerminal = true;
          id = args[i + 1];
          i++;
          break;
        case '--terminal-admin':
          setEnvTerminalAdmin();
          isTerminal = true;
          id = args[i + 1];
          i++;
          break;
        case '--password':
          password = args[i + 1];
          i++;
          break;
        case '--request-approval':
          loginMethod = 'request-approval';
          break;
        default:
          break;
      }
    }
    if (id != null) {
      connect(context, id, 
        isFileTransfer: isFileTransfer, 
        isViewCamera: isViewCamera, 
        isTerminal: isTerminal,
        loginMethod: loginMethod,
        password: password);
    }
  }
}

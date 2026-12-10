import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/common/uu_theme.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart';
import 'package:flutter_hbb/common/widgets/peer_card.dart' show TagPainter;
import 'package:flutter_hbb/desktop/widgets/uu/uu_i18n.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/peer_tab_model.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// UU 风格的设备卡片。
///
/// 只负责展示和两个动作（连接、更多菜单），数据由调用方传入，
/// 不自己加载，方便在不同面板里复用。
class UuPeerCard extends StatefulWidget {
  final Peer peer;
  /// 这张卡片属于哪个面板（决定右键菜单里能做什么）
  final PeerTabIndex tab;
  final VoidCallback onConnect;
  final VoidCallback? onRemove;
  /// 重命名/删除/加收藏之后通知外层刷新
  final VoidCallback? onChanged;

  const UuPeerCard({
    Key? key,
    required this.peer,
    required this.tab,
    required this.onConnect,
    this.onRemove,
    this.onChanged,
  }) : super(key: key);

  @override
  State<UuPeerCard> createState() => _UuPeerCardState();
}

class _UuPeerCardState extends State<UuPeerCard> {
  bool _hovering = false;

  /// 地址簿标签色条。旧卡片在右上角画一串半圆色块，这里沿用同一个 painter。
  List<Color> get _tagColors => widget.peer.tags
      .take(25)
      .map((e) => gFFI.abModel.getCurrentAbTagColor(e))
      .toList();

  String get _title =>
      widget.peer.alias.isNotEmpty ? widget.peer.alias : formatID(widget.peer.id);

  String get _subtitle {
    final p = widget.peer;
    if (p.alias.isNotEmpty) return formatID(p.id);
    final name = [
      if (p.username.isNotEmpty) p.username,
      if (p.hostname.isNotEmpty) p.hostname,
    ].join('@');
    return name.isEmpty ? formatID(p.id) : name;
  }

  /// 在线状态文案。
  ///
  /// 上游语言表里没有 "Online"/"Offline" 这两个 key（只有 tooltip 在用，
  /// 英文环境下才碰巧能读），translate() 查不到会原样返回 key。
  /// 这里检测到没翻译就退回中文，避免中文界面里露出英文。
  String get _statusText {
    return widget.peer.online
        ? uuT('Online', '在线')
        : uuT('Offline', '离线');
  }

  @override
  Widget build(BuildContext context) {
    final p = UuPalette.of(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        onDoubleTap: widget.onConnect,
        child: Stack(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              height: 104,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: p.panel,
                borderRadius: UuTheme.borderRadiusContainer,
                border: Border.all(
                  color: _hovering ? p.brandBorder : p.borderLight,
                ),
                boxShadow: _hovering
                    ? [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.08),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : null,
              ),
              child: _buildBody(context, p),
            ),
            // 标签色条：贴在卡片右上角，和旧卡片位置一致
            if (_tagColors.isNotEmpty)
              Positioned(
                top: 6,
                right: 10,
                child: Tooltip(
                  message:
                      '${translate('Tags')}: ${widget.peer.tags.join(', ')}',
                  child: CustomPaint(
                    painter: TagPainter(radius: 3, colors: _tagColors),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, UuPalette p) {
    return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _platformIcon(p),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: UuTheme.fontBody,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  _statusDot(p),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                _subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: UuTheme.fontCaption,
                  color: p.textTertiary,
                ),
              ),
              const Spacer(),
              Row(
                children: [
                  // 上游语言表里没有 "Online"/"Offline" 这两个 key，
                  // 直接显示会漏出英文；这里只用状态点 + 悬停提示，
                  // 和旧卡片的 getOnline() 行为一致。
                  Tooltip(
                    message: translate(
                        widget.peer.online ? 'Online' : 'Offline'),
                    waitDuration: const Duration(seconds: 1),
                    child: Text(
                      _statusText,
                      style: TextStyle(
                        fontSize: UuTheme.fontCaption,
                        color:
                            widget.peer.online ? p.success : p.textPlaceholder,
                      ),
                    ),
                  ),
                  const Spacer(),
                  // 悬停才可见，但**不能**写成 if (_hovering) ... 把它从树上摘掉。
                  // 原因：点开「更多」菜单后鼠标移到弹层上，卡片收到 onExit
                  // 触发重建，按钮被卸载；而 PopupMenuButton 在菜单关闭时
                  // 会先检查 mounted，为 false 就直接 return，onSelected 永远
                  // 不回调 —— 表现就是菜单点了没反应（加收藏无效就是这个）。
                  // 用 opacity + IgnorePointer 常驻：状态不丢，点不到也不吃事件。
                  IgnorePointer(
                    ignoring: !_hovering,
                    child: AnimatedOpacity(
                      opacity: _hovering ? 1 : 0,
                      duration: const Duration(milliseconds: 90),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _connectButton(p),
                          const SizedBox(width: 4),
                          _menuButton(p),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          );
  }

  Widget _statusDot(UuPalette p) {
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: widget.peer.online ? p.success : p.offline,
      ),
    );
  }

  /// 平台图标。assets 里的 svg 是白色描边（原本画在深色底上），
  /// 这里统一用文字色重绘，浅色/深色主题下都看得见。
  Widget _platformIcon(UuPalette p) {
    final platform = widget.peer.platform;
    String? name;
    if (platform.isEmpty) {
      name = null;
    } else if (platform == kPeerPlatformMacOS) {
      name = 'mac';
    } else if (platform == kPeerPlatformLinux) {
      name = 'linux';
    } else if (platform == kPeerPlatformAndroid) {
      name = 'android';
    } else {
      name = 'win';
    }
    if (name == null) return const SizedBox(width: 18, height: 18);
    return SvgPicture.asset(
      'assets/$name.svg',
      width: 18,
      height: 18,
      colorFilter: ColorFilter.mode(p.textSecondary, BlendMode.srcIn),
    );
  }

  Widget _connectButton(UuPalette p) {
    return SizedBox(
      height: 24,
      child: ElevatedButton(
        onPressed: widget.onConnect,
        style: ElevatedButton.styleFrom(
          backgroundColor: p.brand,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          minimumSize: const Size(0, 24),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape:
              RoundedRectangleBorder(borderRadius: UuTheme.borderRadiusButton),
        ),
        child: Text(
          translate('Connect'),
          style: const TextStyle(fontSize: 12),
        ),
      ),
    );
  }

  Widget _menuButton(UuPalette p) {
    return SizedBox(
      width: 24,
      height: 24,
      child: PopupMenuButton<String>(
        tooltip: translate('More'),
        padding: EdgeInsets.zero,
        iconSize: 16,
        icon: Icon(Icons.more_horiz, size: 16, color: p.textSecondary),
        position: PopupMenuPosition.under,
        onSelected: _onMenuSelected,
        itemBuilder: (context) => _menuItems(context, p),
      ),
    );
  }

  List<PopupMenuEntry<String>> _menuItems(BuildContext context, UuPalette p) {
    final style = TextStyle(fontSize: 13, color: p.textPrimary);
    return [
      PopupMenuItem(
        value: 'connect',
        height: 34,
        child: Text(translate('Connect'), style: style),
      ),
      PopupMenuItem(
        value: 'copy',
        height: 34,
        child: Text(_menuCopyText, style: style),
      ),
      PopupMenuItem(
        value: 'rename',
        height: 34,
        child: Text(translate('Rename'), style: style),
      ),
      // 最近/局域网可以加收藏；收藏面板可以取消收藏
      if (widget.tab == PeerTabIndex.recent ||
          widget.tab == PeerTabIndex.lan)
        PopupMenuItem(
          value: 'fav',
          height: 34,
          child: Text(translate('Add to Favorites'), style: style),
        ),
      if (widget.tab == PeerTabIndex.fav)
        PopupMenuItem(
          value: 'unfav',
          height: 34,
          child: Text(translate('Remove from Favorites'), style: style),
        ),
      if (widget.onRemove != null)
        PopupMenuItem(
          value: 'remove',
          height: 34,
          child: Text(
            translate('Delete'),
            style: TextStyle(fontSize: 13, color: p.danger),
          ),
        ),
    ];
  }

  void _onMenuSelected(String v) async {
    switch (v) {
      case 'connect':
        widget.onConnect();
        break;
      case 'copy':
        Clipboard.setData(ClipboardData(text: widget.peer.id));
        showToast(translate('Copied'));
        break;
      case 'rename':
        final oldName =
            await bind.mainGetPeerOption(id: widget.peer.id, key: 'alias');
        renameDialog(
          oldName: oldName,
          onSubmit: (String newName) async {
            if (newName == oldName) return;
            if (widget.tab == PeerTabIndex.ab) {
              await gFFI.abModel.changeAlias(id: widget.peer.id, alias: newName);
            }
            await bind.mainSetPeerAlias(id: widget.peer.id, alias: newName);
            showToast(translate('Successful'));
            widget.onChanged?.call();
          },
        );
        break;
      case 'fav':
        final favs = (await bind.mainGetFav()).toList();
        if (!favs.contains(widget.peer.id)) {
          favs.add(widget.peer.id);
          await bind.mainStoreFav(favs: favs);
          showToast(translate('Successful'));
          // 立刻刷新收藏面板，否则要等用户切一次页签才看得到
          bind.mainLoadFavPeers();
          widget.onChanged?.call();
        }
        break;
      case 'unfav':
        final favs = (await bind.mainGetFav()).toList();
        if (favs.remove(widget.peer.id)) {
          await bind.mainStoreFav(favs: favs);
          showToast(translate('Successful'));
          widget.onChanged?.call();
        }
        break;
      case 'remove':
        widget.onRemove?.call();
        break;
    }
  }

  /// "Copy ID" 这个 key 上游语言表里没有，中文界面会漏英文，这里兜底
  String get _menuCopyText {
    return uuT('Copy ID', '复制 ID');
  }
}

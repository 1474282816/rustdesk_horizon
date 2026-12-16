import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/common/uu_theme.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart';
import 'package:flutter_hbb/common/widgets/peer_card.dart'
    show TagPainter, localPeerIdFuture;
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

  /// 这张卡片是不是本机。
  ///
  /// 本机没有任何「连到自己」的意义，所以不能给连接按钮 —— 但也不能把本机
  /// 从列表里删掉，用户需要看到自己这台在不在线、叫什么名字。折中做法是
  /// 把连接按钮换成「本机」标签，菜单里也去掉连接项。
  bool _isSelf = false;

  @override
  void initState() {
    super.initState();
    _resolveSelf();
  }

  Future<void> _resolveSelf() async {
    // localPeerIdFuture() 内部已经有缓存，这里每张卡片调一次不会重复问 FFI
    final id = await localPeerIdFuture();
    if (!mounted) return;
    final self = id.isNotEmpty && id == widget.peer.id;
    if (self != _isSelf) setState(() => _isSelf = self);
  }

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
        // 本机不响应双击连接
        onDoubleTap: _isSelf ? null : widget.onConnect,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: p.panel,
            borderRadius: UuTheme.borderRadiusCard,
            border: Border.all(
              color: _hovering ? p.brandBorder : p.borderLight,
            ),
            boxShadow: _hovering
                ? [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.10),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: ClipRRect(
            borderRadius: UuTheme.borderRadiusCard,
            child: Column(
              children: [
                _preview(p),
                Expanded(child: _buildBody(context, p)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 顶部预览区：平台色渐变 + 大号平台图标水印 + 在线状态胶囊。
  ///
  /// 这里还没有接实时缩略图（那需要给每台设备开一路低帧率预览流），
  /// 先用「平台壁纸」把卡片撑成设备墙的体量，信息密度和 DeskHub 一致。
  Widget _preview(UuPalette p) {
    final color = _platformColor(p);
    return Container(
      height: 108,
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color.withOpacity(0.24),
            color.withOpacity(0.05),
          ],
        ),
      ),
      child: Stack(
        children: [
          Center(
            child: Opacity(
              opacity: 0.55,
              child: _platformIcon(p, size: 46, color: color),
            ),
          ),
          Positioned(left: 10, top: 10, child: _statusPill(p)),
          if (_tagColors.isNotEmpty)
            Positioned(
              top: 10,
              right: 10,
              child: Tooltip(
                message: '${translate('Tags')}: ${widget.peer.tags.join(', ')}',
                child: CustomPaint(
                  painter: TagPainter(radius: 3, colors: _tagColors),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, UuPalette p) {
    // 动作按钮常驻：设备墙是「一眼扫过去点一个」的界面，
    // 悬停才出现会让用户以为卡片不能点。
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: UuTheme.fontBody,
              fontWeight: FontWeight.w600,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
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
              _platformChip(p),
              const Spacer(),
              // 本机显示标签，远端显示连接按钮
              if (_isSelf) _selfDeviceTag(p) else _connectButton(p),
              const SizedBox(width: 2),
              _menuButton(p),
            ],
          ),
        ],
      ),
    );
  }

  /// 「本机」标签，替代连接按钮。
  ///
  /// 尺寸和连接按钮对齐（高 24、圆角一致），否则同一行里本机卡片会比
  /// 其它卡片矮一截，设备墙看起来是歪的。
  Widget _selfDeviceTag(UuPalette p) {
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: p.brandLight,
        borderRadius: UuTheme.borderRadiusButton,
        border: Border.all(color: p.brandBorder),
      ),
      child: Text(
        uuT('This device', '本机'),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: p.brand,
        ),
      ),
    );
  }

  Widget _statusPill(UuPalette p) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: p.panel.withOpacity(0.88),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: p.borderLight),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.peer.online ? p.success : p.offline,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            _statusText,
            style: TextStyle(
              fontSize: 11,
              color: widget.peer.online ? p.success : p.textTertiary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _platformChip(UuPalette p) {
    final platform = widget.peer.platform;
    if (platform.isEmpty) return const SizedBox.shrink();
    final color = _platformColor(p);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        platform,
        style: TextStyle(fontSize: 11, color: color),
      ),
    );
  }

  Color _platformColor(UuPalette p) {
    switch (widget.peer.platform) {
      case kPeerPlatformMacOS:
        return const Color(0xFF8E8E93);
      case kPeerPlatformLinux:
        return const Color(0xFFE6A23C);
      case kPeerPlatformAndroid:
        return const Color(0xFF52C41A);
      case kPeerPlatformWindows:
        return p.brand;
      default:
        return p.brand;
    }
  }

  /// 平台图标。assets 里的 svg 是白色描边（原本画在深色底上），
  /// 这里统一用文字色重绘，浅色/深色主题下都看得见。
  Widget _platformIcon(UuPalette p, {double size = 18, Color? color}) {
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
    if (name == null) return SizedBox(width: size, height: size);
    return SvgPicture.asset(
      'assets/$name.svg',
      width: size,
      height: size,
      colorFilter:
          ColorFilter.mode(color ?? p.textSecondary, BlendMode.srcIn),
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
      // 本机没有「连到自己」的入口
      if (!_isSelf)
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

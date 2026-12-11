import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/uu_theme.dart';
import 'package:flutter_hbb/desktop/widgets/uu/uu_peer_card.dart';
import 'package:flutter_hbb/desktop/widgets/uu/uu_i18n.dart';
import 'package:flutter_hbb/models/ab_model.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/peer_tab_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';

/// 设备网格：按面板类型取对应的 Peers 模型，渲染 UU 卡片。
///
/// 数据源和旧界面完全一致（recent / fav / lan / ab / group），
/// 只是换了一套卡片外观。
class UuPeerGrid extends StatefulWidget {
  final PeerTabIndex tab;
  final String searchText;

  /// 面板里没有设备时的文案
  final String? emptyText;

  const UuPeerGrid({
    Key? key,
    required this.tab,
    this.searchText = '',
    this.emptyText,
  }) : super(key: key);

  @override
  State<UuPeerGrid> createState() => _UuPeerGridState();
}

class _UuPeerGridState extends State<UuPeerGrid> {
  /// 首帧还没拿到数据时为 true，避免直接闪一下“无设备”空状态
  bool _loading = true;

  /// 在线状态轮询。
  ///
  /// 为什么必须自己轮询：`peer.online` 只会在收到 `callback_query_onlines`
  /// 事件时被置位，而这个查询不会自动发生 —— 上游是 peers_view 里的
  /// `_startCheckOnlines` 在推。UU 这套网格是另写的，没有那段逻辑，
  /// 结果所有设备永远显示“离线”。
  Timer? _onlineTimer;

  /// 公共服务器下查询代价高，间隔拉长；自建服务器可以勤快点。
  Duration _onlineInterval = const Duration(seconds: 20);

  Peers get _model {
    switch (widget.tab) {
      case PeerTabIndex.recent:
        return gFFI.recentPeersModel;
      case PeerTabIndex.fav:
        return gFFI.favoritePeersModel;
      case PeerTabIndex.lan:
        return gFFI.lanPeersModel;
      case PeerTabIndex.ab:
        return gFFI.abModel.peersModel;
      case PeerTabIndex.group:
        return gFFI.groupModel.peersModel;
    }
  }

  @override
  void initState() {
    super.initState();
    _model.addListener(_onModelChanged);
    _load();
    _initOnlinePolling();
    // 加载请求是异步的，给一个短窗口期；期间仍为空就显示加载态
    Future.delayed(const Duration(milliseconds: 400), () {
      if (mounted && _loading) setState(() => _loading = false);
    });
  }

  Future<void> _initOnlinePolling() async {
    try {
      final isPublic = await bind.mainIsUsingPublicServer();
      _onlineInterval =
          isPublic ? const Duration(seconds: 20) : const Duration(seconds: 6);
    } catch (e) {
      debugPrint('mainIsUsingPublicServer failed: $e');
    }
    if (!mounted) return;
    _onlineTimer?.cancel();
    _onlineTimer = Timer.periodic(_onlineInterval, (_) => _queryOnlines());
  }

  /// 把当前面板里的设备 ID 交给 Rust 查在线状态；
  /// 结果通过 callback_query_onlines 事件回到 Peers 模型，触发重建。
  void _queryOnlines() {
    if (!mounted) return;
    final ids = _model.peers
        .map((e) => e.id)
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    if (ids.isEmpty) return;
    try {
      bind.queryOnlines(ids: ids);
    } catch (e) {
      debugPrint('queryOnlines failed: $e');
    }
  }

  @override
  void didUpdateWidget(covariant UuPeerGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tab != widget.tab) {
      // 换面板：把监听挪到新的模型上
      _detach(oldWidget.tab);
      _model.addListener(_onModelChanged);
      _load();
    }
  }

  @override
  void dispose() {
    _onlineTimer?.cancel();
    _detach(widget.tab);
    super.dispose();
  }

  void _detach(PeerTabIndex tab) {
    Peers model;
    switch (tab) {
      case PeerTabIndex.recent:
        model = gFFI.recentPeersModel;
        break;
      case PeerTabIndex.fav:
        model = gFFI.favoritePeersModel;
        break;
      case PeerTabIndex.lan:
        model = gFFI.lanPeersModel;
        break;
      case PeerTabIndex.ab:
        model = gFFI.abModel.peersModel;
        break;
      case PeerTabIndex.group:
        model = gFFI.groupModel.peersModel;
        break;
    }
    model.removeListener(_onModelChanged);
  }

  void _onModelChanged() {
    if (mounted) {
      setState(() {
        if (_model.peers.isNotEmpty) _loading = false;
      });
      // 列表刚刷新完立刻查一次，避免新加载的设备一直显示离线
      if (_model.event == UpdateEvent.load) _queryOnlines();
    }
  }

  void _load() {
    switch (widget.tab) {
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

  List<Peer> get _peers {
    final text = widget.searchText.trim().toLowerCase();
    if (text.isEmpty) return _model.peers;
    return _model.peers.where((p) {
      final hay = '${p.id} ${p.alias} ${p.username} ${p.hostname}'.toLowerCase();
      return hay.contains(text);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final peers = _peers;
    if (peers.isEmpty) {
      if (_loading) return _loadingState(context);
      return _emptyState(context);
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 264,
        mainAxisExtent: 208,
        crossAxisSpacing: 14,
        mainAxisSpacing: 14,
      ),
      itemCount: peers.length,
      itemBuilder: (context, i) {
        final peer = peers[i];
        return UuPeerCard(
          key: ValueKey('${widget.tab.index}-${peer.id}'),
          peer: peer,
          tab: widget.tab,
          onConnect: () => connect(context, peer.id),
          onRemove: _canRemove ? () => _remove(peer) : null,
          onChanged: _onModelChanged,
        );
      },
    );
  }

  bool get _canRemove =>
      widget.tab == PeerTabIndex.recent || widget.tab == PeerTabIndex.lan;

  void _remove(Peer peer) {
    if (widget.tab == PeerTabIndex.recent) {
      bind.mainRemovePeer(id: peer.id);
      bind.mainLoadRecentPeers();
    } else if (widget.tab == PeerTabIndex.lan) {
      bind.mainRemoveDiscovered(id: peer.id);
      bind.mainLoadLanPeers();
    }
  }

  Widget _emptyState(BuildContext context) {
    final p = UuPalette.of(context);
    final text = widget.searchText.trim().isNotEmpty
        ? uuT('No matching device', '没有匹配的设备')
        : (widget.emptyText ?? _defaultEmptyText());
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.sentiment_dissatisfied_outlined,
              size: 44, color: p.textPlaceholder),
          const SizedBox(height: 12),
          Text(
            text,
            style: TextStyle(fontSize: UuTheme.fontBody, color: p.textTertiary),
          ),
        ],
      ),
    );
  }

  Widget _loadingState(BuildContext context) {
    final p = UuPalette.of(context);
    return Center(
      child: SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: p.brand,
        ),
      ),
    );
  }

  String _defaultEmptyText() {
    switch (widget.tab) {
      case PeerTabIndex.recent:
        return translate('empty_recent_tip');
      case PeerTabIndex.fav:
        return translate('empty_favorite_tip');
      case PeerTabIndex.lan:
        return translate('empty_lan_tip');
      case PeerTabIndex.ab:
        return translate('empty_address_book_tip');
      case PeerTabIndex.group:
        // 上游没有 empty_group_tip 这个 key，这里直接写死文案
        return uuT('No accessible device', '没有可访问的设备');
    }
  }
}

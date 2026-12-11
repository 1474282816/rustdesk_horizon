import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/uu_theme.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

final _isExtracting = false.obs;

/// 当前正在进行的更新下载。
///
/// 下载进度不再用悬浮卡片/对话框，而是挂在主侧栏底部（见 UuSidebar）。
/// 这里只维护「有没有下载任务」和完成状态，具体进度由挂载在侧栏里的
/// [UpdateProgress] 自己轮询。
class UpdateDownloadInfo {
  final String releasePageUrl;
  final String downloadUrl;
  final RxBool done = false.obs;
  UpdateDownloadInfo(this.releasePageUrl, this.downloadUrl);
}

final updateDownloadRx = Rxn<UpdateDownloadInfo>();

void handleUpdate(String releasePageUrl) {
  _isExtracting.value = false;
  String downloadUrl = releasePageUrl.replaceAll('tag', 'download');
  String version = downloadUrl.substring(downloadUrl.lastIndexOf('/') + 1);
  final String downloadFile =
      bind.mainGetCommonSync(key: 'download-file-$version');
  if (downloadFile.startsWith('error:')) {
    final error = downloadFile.replaceFirst('error:', '');
    msgBox(gFFI.sessionId, 'custom-nocancel-nook-hasclose', 'Error', error,
        releasePageUrl, gFFI.dialogManager);
    return;
  }
  downloadUrl = '$downloadUrl/$downloadFile';

  // UU 布局下挂到左侧栏底部；其它布局没有侧栏可挂，退回对话框
  // 和 DesktopTabPage.isUuLayoutEnabled 一致：被控端不套 UU 布局
  final uuLayout = !bind.isIncomingOnly() &&
      bind.mainGetLocalOption(key: kOptionUuLayout) != 'N';
  if (uuLayout) {
    updateDownloadRx.value = UpdateDownloadInfo(releasePageUrl, downloadUrl);
  } else {
    _showUpdateDialog(releasePageUrl, downloadUrl);
  }
}

/// 兜底：拿不到主窗口 overlay 时（极早期调用）仍然用对话框，
/// 保证下载流程可用，不至于点了「更新」没反应。
void _showUpdateDialog(String releasePageUrl, String downloadUrl) {
  SimpleWrapper downloadId = SimpleWrapper('');
  SimpleWrapper<VoidCallback> onCanceled = SimpleWrapper(() {});
  gFFI.dialogManager.dismissAll();
  gFFI.dialogManager.show((setState, close, context) {
    return CustomAlertDialog(
        title: Obx(() => Text(translate(_isExtracting.isTrue
            ? 'Preparing for installation ...'
            : 'Downloading {$appName}'))),
        content:
            UpdateProgress(releasePageUrl, downloadUrl, downloadId, onCanceled)
                .marginSymmetric(horizontal: 8)
                .paddingOnly(top: 12),
        actions: [
          if (_isExtracting.isFalse) dialogButton(translate('Cancel'), onPressed: () async {
            onCanceled.value();
            await bind.mainSetCommon(
                key: 'cancel-downloader', value: downloadId.value);
            // Wait for the downloader to be removed.
            for (int i = 0; i < 10; i++) {
              await Future.delayed(const Duration(milliseconds: 300));
              final isCanceled = 'error:Downloader not found' ==
                  await bind.mainGetCommon(
                      key: 'download-data-${downloadId.value}');
              if (isCanceled) {
                break;
              }
            }
            close();
          }, isOutline: true),
        ]);
  });
}

class UpdateProgress extends StatefulWidget {
  final String releasePageUrl;
  final String downloadUrl;
  final SimpleWrapper downloadId;
  final SimpleWrapper onCanceled;
  /// 下载完成后回调（非模态卡片用它切换成「下载完成」状态）。
  /// 为空时保持旧行为：直接弹安装确认框。
  final VoidCallback? onCompleted;
  /// 侧栏用的紧凑版：百分比/速度一行、细进度条、大小一行。
  final bool compact;
  UpdateProgress(
      this.releasePageUrl, this.downloadUrl, this.downloadId, this.onCanceled,
      {this.onCompleted, this.compact = false, Key? key})
      : super(key: key);

  @override
  State<UpdateProgress> createState() => UpdateProgressState();
}

class UpdateProgressState extends State<UpdateProgress> {
  Timer? _timer;
  int? _totalSize;
  int _downloadedSize = 0;
  int _getDataFailedCount = 0;
  /// 平滑后的下载速度（字节/秒）。每 300ms 采样一次，指数平滑避免数字乱跳。
  double _speed = 0;
  int _lastSampleBytes = 0;
  DateTime _lastSampleTime = DateTime.now();
  final String _eventKeyDownloadNewVersion = 'download-new-version';
  final String _eventKeyExtractUpdateDmg = 'extract-update-dmg';

  @override
  void initState() {
    super.initState();
    widget.onCanceled.value = () {
      cancelQueryTimer();
    };
    platformFFI.registerEventHandler(_eventKeyDownloadNewVersion,
        _eventKeyDownloadNewVersion, handleDownloadNewVersion,
        replace: true);
    bind.mainSetCommon(key: 'download-new-version', value: widget.downloadUrl);
    if (isMacOS) {
      platformFFI.registerEventHandler(_eventKeyExtractUpdateDmg,
          _eventKeyExtractUpdateDmg, handleExtractUpdateDmg,
          replace: true);
    }
  }

  @override
  void dispose() {
    cancelQueryTimer();
    platformFFI.unregisterEventHandler(
        _eventKeyDownloadNewVersion, _eventKeyDownloadNewVersion);
    if (isMacOS) {
      platformFFI.unregisterEventHandler(
          _eventKeyExtractUpdateDmg, _eventKeyExtractUpdateDmg);
    }
    super.dispose();
  }

  void cancelQueryTimer() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> handleDownloadNewVersion(Map<String, dynamic> evt) async {
    if (evt.containsKey('id')) {
      widget.downloadId.value = evt['id'] as String;
      _timer = Timer.periodic(const Duration(milliseconds: 300), (timer) {
        _updateDownloadData();
      });
    } else {
      if (evt.containsKey('error')) {
        _onError(evt['error'] as String);
      } else {
        // unreachable
        _onError('$evt');
      }
    }
  }

  // `isExtractDmg` is true when handling extract-update-dmg event.
  // It's a rare case that the dmg file is corrupted and cannot be extracted.
  void _onError(String error, {bool isExtractDmg = false}) {
    cancelQueryTimer();

    debugPrint(
        '${isExtractDmg ? "Extract" : "Download"} new version error: $error');
    final msgBoxType = 'custom-nocancel-nook-hasclose';
    final msgBoxTitle = 'Error';
    final msgBoxText = 'download-new-version-failed-tip';
    final dialogManager = gFFI.dialogManager;

    close() {
      dialogManager.dismissAll();
    }

    jumplink() {
      launchUrl(Uri.parse(widget.releasePageUrl));
      dialogManager.dismissAll();
    }

    retry() {
      dialogManager.dismissAll();
      handleUpdate(widget.releasePageUrl);
    }

    final List<Widget> buttons = [
      dialogButton('Download', onPressed: jumplink),
      if (!isExtractDmg) dialogButton('Retry', onPressed: retry),
      dialogButton('Close', onPressed: close),
    ];
    dialogManager.dismissAll();
    dialogManager.show(
      (setState, close, context) => CustomAlertDialog(
        title: null,
        content: SelectionArea(
            child: msgboxContent(msgBoxType, msgBoxTitle, msgBoxText)),
        actions: buttons,
      ),
      tag: '$msgBoxType-$msgBoxTitle-$msgBoxTitle',
    );
  }

  void _updateDownloadData() {
    String err = '';
    String downloadData =
        bind.mainGetCommonSync(key: 'download-data-${widget.downloadId.value}');
    if (downloadData.startsWith('error:')) {
      err = downloadData.substring('error:'.length);
    } else {
      try {
        jsonDecode(downloadData).forEach((key, value) {
          if (key == 'total_size') {
            if (value != null && value is int) {
              _totalSize = value;
            }
          } else if (key == 'downloaded_size') {
            _downloadedSize = value as int;
          } else if (key == 'error') {
            if (value != null) {
              err = value.toString();
            }
          }
        });
      } catch (e) {
        _getDataFailedCount += 1;
        debugPrint(
            'Failed to get download data ${widget.downloadUrl}, error $e');
        if (_getDataFailedCount > 3) {
          err = e.toString();
        }
      }
    }
    if (err != '') {
      _onError(err);
    } else {
      // 采样下载速度：300ms 轮询一次，增量 / 时间差，再和上一次做平滑
      final now = DateTime.now();
      final dtMs = now.difference(_lastSampleTime).inMilliseconds;
      if (dtMs >= 200) {
        final delta = _downloadedSize - _lastSampleBytes;
        if (delta >= 0) {
          final instant = delta * 1000.0 / dtMs;
          _speed = _speed <= 0 ? instant : _speed * 0.7 + instant * 0.3;
        }
        _lastSampleBytes = _downloadedSize;
        _lastSampleTime = now;
      }
      if (_totalSize != null && _downloadedSize >= _totalSize!) {
        cancelQueryTimer();
        bind.mainSetCommon(
            key: 'remove-downloader', value: widget.downloadId.value);
        if (_totalSize == 0) {
          _onError('The download file size is 0.');
        } else {
          setState(() {});
          if (isMacOS) {
            bind.mainSetCommon(
                key: 'extract-update-dmg', value: widget.downloadUrl);
            _isExtracting.value = true;
          } else {
            if (widget.onCompleted != null) {
              widget.onCompleted!();
            } else {
              updateMsgBox();
            }
          }
        }
      } else {
        setState(() {});
      }
    }
  }

  void updateMsgBox() {
    msgBox(
      gFFI.sessionId,
      'custom-nocancel',
      '{$appName} Update',
      '{$appName}-to-update-tip',
      '',
      gFFI.dialogManager,
      onSubmit: () {
        debugPrint('Downloaded, update to new version now');
        bind.mainSetCommon(key: 'update-me', value: widget.downloadUrl);
      },
      submitTimeout: 5,
    );
  }

  Future<void> handleExtractUpdateDmg(Map<String, dynamic> evt) async {
    _isExtracting.value = false;
    if (evt.containsKey('err') && (evt['err'] as String).isNotEmpty) {
      _onError(evt['err'] as String, isExtractDmg: true);
    } else {
      updateMsgBox();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = UuPalette.of(context);
    final extracting = _isExtracting.isTrue;
    final total = _totalSize ?? 0;
    final progress = total > 0
        ? (_downloadedSize / total).clamp(0.0, 1.0).toDouble()
        : null;
    final remainSeconds = (total > _downloadedSize && _speed > 1024)
        ? (total - _downloadedSize) / _speed
        : null;
    if (widget.compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                extracting
                    ? '--'
                    : (progress == null
                        ? '--'
                        : '${(progress * 100).toStringAsFixed(1)}%'),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                  height: 1.1,
                ),
              ),
              const Spacer(),
              if (!extracting && _speed > 0)
                Text(
                  '${_formatSize(_speed)}/s',
                  style: TextStyle(fontSize: 11, color: p.textTertiary),
                ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: extracting ? null : (progress ?? 0.0),
              minHeight: 6,
              backgroundColor: p.borderLight,
              valueColor: AlwaysStoppedAnimation<Color>(p.brand),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                extracting
                    ? ''
                    : '${_formatSize(_downloadedSize.toDouble())} / ${_formatSize(total.toDouble())}',
                style: TextStyle(fontSize: 11, color: p.textSecondary),
              ),
              const Spacer(),
              if (remainSeconds != null && remainSeconds > 0)
                Text(
                  _formatDuration(remainSeconds),
                  style: TextStyle(fontSize: 11, color: p.textTertiary),
                ),
            ],
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              extracting
                  ? translate('Preparing for installation ...')
                  : (progress == null
                      ? '--'
                      : '${(progress * 100).toStringAsFixed(1)}%'),
              style: TextStyle(
                fontSize: extracting ? 15 : 22,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
                height: 1.1,
              ),
            ),
            const Spacer(),
            if (!extracting && _speed > 0)
              Text(
                '${_formatSize(_speed)}/s',
                style: TextStyle(fontSize: 12, color: p.textTertiary),
              ),
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: extracting ? null : (progress ?? 0.0),
            minHeight: 8,
            backgroundColor: p.borderLight,
            valueColor: AlwaysStoppedAnimation<Color>(p.brand),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Text(
              extracting
                  ? ''
                  : '${_formatSize(_downloadedSize.toDouble())} / ${_formatSize(total.toDouble())}',
              style: TextStyle(fontSize: 12, color: p.textSecondary),
            ),
            const Spacer(),
            if (remainSeconds != null && remainSeconds > 0)
              Text(
                '${translate('Remaining')} ${_formatDuration(remainSeconds)}',
                style: TextStyle(fontSize: 12, color: p.textTertiary),
              ),
          ],
        ),
      ],
    );
  }

  static String _formatSize(double bytes) {
    if (bytes < 1024) return '${bytes.toStringAsFixed(0)} B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  static String _formatDuration(double seconds) {
    final s = seconds.clamp(0, 359999).toInt();
    if (s < 60) return '${s}s';
    final m = s ~/ 60;
    final r = s % 60;
    return '${m}m ${r.toString().padLeft(2, '0')}s';
  }
}

/// 左侧栏底部的下载进度块。
///
/// 不再是悬浮卡片/对话框，而是嵌在菜单里的一块：用户点开侧栏就能看到，
/// 也不遮任何内容区。
class UpdateSidebarCard extends StatefulWidget {
  final UpdateDownloadInfo info;

  const UpdateSidebarCard({Key? key, required this.info}) : super(key: key);

  @override
  State<UpdateSidebarCard> createState() => _UpdateSidebarCardState();
}

class _UpdateSidebarCardState extends State<UpdateSidebarCard> {
  final SimpleWrapper downloadId = SimpleWrapper('');
  final SimpleWrapper<VoidCallback> onCanceled = SimpleWrapper(() {});
  bool _closing = false;

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    if (!widget.info.done.value) {
      onCanceled.value();
      await bind.mainSetCommon(
          key: 'cancel-downloader', value: downloadId.value);
      // 等下载器退出，避免残留进程继续写文件
      for (int i = 0; i < 10; i++) {
        await Future.delayed(const Duration(milliseconds: 300));
        final isCanceled = 'error:Downloader not found' ==
            await bind.mainGetCommon(key: 'download-data-${downloadId.value}');
        if (isCanceled) break;
      }
    }
    updateDownloadRx.value = null;
  }

  void _install() {
    bind.mainSetCommon(key: 'update-me', value: widget.info.downloadUrl);
    updateDownloadRx.value = null;
  }

  @override
  Widget build(BuildContext context) {
    final p = UuPalette.of(context);
    return Obx(() {
      final done = widget.info.done.value;
      return Container(
        margin: const EdgeInsets.fromLTRB(8, 6, 8, 6),
        padding: const EdgeInsets.fromLTRB(10, 8, 8, 10),
        decoration: BoxDecoration(
          color: p.panel,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: p.borderLight),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  done
                      ? Icons.check_circle_outline
                      : Icons.download_outlined,
                  size: 14,
                  color: done ? p.success : p.brand,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    done
                        ? translate('Download complete')
                        : translate('Downloading {$appName}'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                ),
                InkWell(
                  onTap: _close,
                  borderRadius: BorderRadius.circular(5),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child:
                        Icon(Icons.close, size: 14, color: p.textTertiary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            UpdateProgress(
              widget.info.releasePageUrl,
              widget.info.downloadUrl,
              downloadId,
              onCanceled,
              compact: true,
              onCompleted: () => widget.info.done.value = true,
            ),
            if (done) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 26,
                child: ElevatedButton(
                  onPressed: _install,
                  style: ElevatedButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 26),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6)),
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                  child: Text(translate('Update now')),
                ),
              ),
            ],
          ],
        ),
      );
    });
  }
}


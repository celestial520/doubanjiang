import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/theme.dart';
import '../core/ui_motion.dart';
import '../providers/app_providers.dart';
import '../services/update_repository.dart';

String _formatBytes(int bytes) {
  if (bytes <= 0) return '';
  final mb = bytes / (1024 * 1024);
  return '${mb.toStringAsFixed(2)} MB';
}

/// 弹出 11 条 GitHub 加速线路并行测速与选择底部弹窗（复刻 nga-material）。
Future<DownloadMirror?> showMirrorSelectorSheet(
  BuildContext context, {
  required DownloadMirror currentMirror,
  String? probeApkUrl,
}) {
  return showModalBottomSheet<DownloadMirror>(
    context: context,
    isScrollControlled: true,
    sheetAnimationStyle: DoubanTheme.sheetAnimation,
    builder: (_) => _MirrorSelectorSheet(
      currentMirror: currentMirror,
      probeApkUrl: probeApkUrl,
    ),
  );
}

class _MirrorSelectorSheet extends ConsumerStatefulWidget {
  const _MirrorSelectorSheet({
    required this.currentMirror,
    this.probeApkUrl,
  });

  final DownloadMirror currentMirror;
  final String? probeApkUrl;

  @override
  ConsumerState<_MirrorSelectorSheet> createState() =>
      _MirrorSelectorSheetState();
}

class _MirrorSelectorSheetState extends ConsumerState<_MirrorSelectorSheet> {
  final Map<DownloadMirror, MirrorProbeResult> _results = {};
  CancelToken? _cancelToken;
  bool _probing = false;

  @override
  void initState() {
    super.initState();
    _startProbe();
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _startProbe() async {
    _cancelToken?.cancel();
    final token = CancelToken();
    _cancelToken = token;
    setState(() {
      _probing = true;
      _results.clear();
    });
    await ref.read(updateRepositoryProvider).probeAllMirrors(
      probeApkUrl: widget.probeApkUrl,
      cancelToken: token,
      onSingleResult: (res) {
        if (!mounted || token.isCancelled) return;
        setState(() => _results[res.mirror] = res);
      },
    );
    if (!mounted || token.isCancelled) return;
    setState(() => _probing = false);
  }

  @override
  Widget build(BuildContext context) {
    final sorted = DownloadMirror.values.toList()
      ..sort((a, b) {
        final ra = _results[a];
        final rb = _results[b];
        if (ra == null && rb == null) return 0;
        if (ra == null) return 1;
        if (rb == null) return -1;
        if (ra.available && !rb.available) return -1;
        if (!ra.available && rb.available) return 1;
        if (ra.available && rb.available) {
          return (ra.latencyMs ?? 99999).compareTo(rb.latencyMs ?? 99999);
        }
        return 0;
      });
    final fastest = UpdateRepository.pickFastestMirror(_results);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
              child: Row(
                children: [
                  const Text(
                    '下载线路测速与选择',
                    style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  if (fastest != null)
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(fastest),
                      child: const Text(
                        '一键选最快',
                        style: TextStyle(
                          color: DoubanColors.green,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  IconButton(
                    tooltip: '重新测速',
                    onPressed: _probing ? null : _startProbe,
                    icon: _probing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: sorted.length,
                itemBuilder: (_, idx) {
                  final m = sorted[idx];
                  final res = _results[m];
                  final selected = m == widget.currentMirror;
                  Widget trailing;
                  if (res == null) {
                    trailing = _probing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('待测', style: TextStyle(color: Colors.grey));
                  } else if (res.available) {
                    final ms = res.latencyMs ?? 0;
                    final color = ms < 600
                        ? DoubanColors.green
                        : (ms < 1500 ? Colors.orange : Colors.deepOrange);
                    trailing = Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${ms}ms${m == fastest ? ' 最快' : ''}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: color,
                        ),
                      ),
                    );
                  } else {
                    trailing = Text(
                      res.error ?? '不可用',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.redAccent,
                      ),
                    );
                  }
                  return ListTile(
                    leading: Icon(
                      selected
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: selected ? DoubanColors.green : Colors.grey,
                    ),
                    title: Text(
                      m.label,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    trailing: trailing,
                    onTap: () => Navigator.of(context).pop(m),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 应用内更新弹窗（支持镜像切换测速、进度条下载、APK 完整性校验及原生调起安装）。
class InAppUpdateDialog extends ConsumerStatefulWidget {
  const InAppUpdateDialog({
    super.key,
    required this.currentVersion,
    required this.release,
  });

  final String currentVersion;
  final AppReleaseInfo release;

  @override
  ConsumerState<InAppUpdateDialog> createState() => _InAppUpdateDialogState();
}

class _InAppUpdateDialogState extends ConsumerState<InAppUpdateDialog> {
  CancelToken? _cancelToken;
  bool _downloading = false;
  bool _waitingPermission = false;
  int _received = 0;
  int _total = 0;
  String? _downloadedPath;
  String? _error;

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _pickMirror() async {
    final current = ref.read(settingsProvider).downloadMirror;
    final picked = await showMirrorSelectorSheet(
      context,
      currentMirror: current,
      probeApkUrl: widget.release.apkDownloadUrl,
    );
    if (picked != null && mounted) {
      await ref.read(settingsProvider.notifier).setDownloadMirror(picked);
    }
  }

  Future<void> _startDownload() async {
    final url = widget.release.apkDownloadUrl;
    if (url == null || url.isEmpty) {
      await launchUrl(
        Uri.parse(widget.release.htmlUrl),
        mode: LaunchMode.externalApplication,
      );
      return;
    }

    final mirror = ref.read(settingsProvider).downloadMirror;
    final token = CancelToken();
    _cancelToken = token;
    setState(() {
      _downloading = true;
      _error = null;
      _received = 0;
      _total = widget.release.apkSize ?? 0;
      _downloadedPath = null;
      _waitingPermission = false;
    });

    try {
      final path = await ref.read(updateRepositoryProvider).downloadApk(
        rawUrl: url,
        versionTag: widget.release.tagName,
        mirror: mirror,
        expectedSizeBytes: widget.release.apkSize,
        cancelToken: token,
        onProgress: (r, t) {
          if (!mounted) return;
          setState(() {
            _received = r;
            if (t > 0) _total = t;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _downloadedPath = path;
      });
      await _install(path);
    } on DioException catch (e) {
      if (!mounted) return;
      if (CancelToken.isCancel(e)) {
        setState(() {
          _downloading = false;
          _error = '已取消下载';
        });
      } else {
        setState(() {
          _downloading = false;
          _error = '下载失败，请点击「切换线路」测速后重试';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = '下载失败：$e';
      });
    }
  }

  Future<void> _install(String path) async {
    try {
      final status = await ApkInstaller.installApk(path);
      if (!mounted) return;
      if (status == ApkInstallStatus.permissionRequired) {
        setState(() => _waitingPermission = true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请先授予「安装未知应用」权限后返回点击安装')),
        );
        await ApkInstaller.openUnknownSourcesSettings();
      } else {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '调起安装失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final mirror = ref.watch(settingsProvider.select((s) => s.downloadMirror));
    final progress = _total > 0 ? (_received / _total).clamp(0.0, 1.0) : null;
    final sizeText = widget.release.apkSize != null
        ? _formatBytes(widget.release.apkSize!)
        : '';

    return PopScope(
      canPop: !_downloading,
      child: AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.system_update_rounded, color: DoubanColors.green),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '发现新版本 ${widget.release.tagName}',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '当前版本 v${widget.currentVersion}${sizeText.isNotEmpty ? ' · 安装包 $sizeText' : ''}',
                style: TextStyle(fontSize: 12.5, color: Colors.grey.shade500),
              ),
              const SizedBox(height: 10),
              if (widget.release.body.trim().isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    widget.release.body.trim(),
                    style: const TextStyle(fontSize: 13, height: 1.45),
                  ),
                ),
              const SizedBox(height: 12),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: _downloading ? null : _pickMirror,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      const Icon(Icons.speed_rounded, size: 17, color: DoubanColors.green),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '线路：${mirror.label}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                      const Text(
                        '测速切换',
                        style: TextStyle(
                          fontSize: 12,
                          color: DoubanColors.green,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_downloading) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 7,
                    color: DoubanColors.green,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _total > 0
                          ? '${_formatBytes(_received)} / ${_formatBytes(_total)}'
                          : _formatBytes(_received),
                      style: const TextStyle(fontSize: 12),
                    ),
                    if (progress != null)
                      Text(
                        '${(progress * 100).toStringAsFixed(0)}%',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: DoubanColors.green,
                        ),
                      ),
                  ],
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: const TextStyle(fontSize: 12.5, color: Colors.redAccent),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (_downloading)
            TextButton(
              onPressed: () => _cancelToken?.cancel(),
              child: const Text('取消下载'),
            )
          else ...[
            TextButton(
              onPressed: () => launchUrl(
                Uri.parse(widget.release.htmlUrl),
                mode: LaunchMode.externalApplication,
              ),
              child: const Text('浏览器下载'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('稍后'),
            ),
            PressScale(
              style: AppPress.pill,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: DoubanColors.green,
                  foregroundColor: Colors.white,
                ),
                onPressed: _downloadedPath != null
                    ? () => _install(_downloadedPath!)
                    : _startDownload,
                child: Text(
                  _downloadedPath != null
                      ? (_waitingPermission ? '继续安装' : '立即安装')
                      : '立即更新',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

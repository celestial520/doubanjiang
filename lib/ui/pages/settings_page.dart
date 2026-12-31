import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/page_transitions.dart';
import '../../core/theme.dart';
import '../../providers/app_providers.dart';
import '../../services/app_settings.dart';
import '../../services/update_repository.dart';
import '../../widgets/in_app_update_dialog.dart';
import 'backup_restore_page.dart';
import 'logs_page.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  String _version = '0.2.0';
  bool _checkingUpdate = false;
  bool _probingRoute = false;
  String? _routeProbeText;

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((info) {
      if (mounted) setState(() => _version = info.version);
    }).catchError((_) {});
  }

  Future<void> _checkUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      final result =
          await ref.read(updateRepositoryProvider).checkForUpdate(_version);
      if (!mounted) return;
      if (!result.hasUpdate) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('当前已是最新版本 v$_version')),
        );
        return;
      }
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => InAppUpdateDialog(
          currentVersion: result.currentVersion,
          release: result.latestRelease,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('检查更新失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  Future<void> _pickMirror() async {
    final current = ref.read(settingsProvider).downloadMirror;
    final picked = await showMirrorSelectorSheet(
      context,
      currentMirror: current,
    );
    if (picked != null && mounted) {
      await ref.read(settingsProvider.notifier).setDownloadMirror(picked);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已切换下载线路：${picked.label}')),
      );
    }
  }

  Future<void> _editCustomApiRoute() async {
    final settings = ref.read(settingsProvider);
    final ctrl = TextEditingController(text: settings.customApiBaseUrl);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('自定义豆瓣接口线路'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: '反代 Base URL',
            hintText: 'https://your-proxy.example.com/rexxar/api/v2',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: DoubanColors.green),
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('保存并启用'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == null || !mounted) return;
    if (saved.isEmpty) {
      await ref
          .read(settingsProvider.notifier)
          .setDoubanApiRoute(DoubanApiRoute.official, customBaseUrl: '');
    } else {
      final normalized = AppSettings.normalizeBaseUrl(saved);
      final uri = Uri.tryParse(normalized);
      final valid = uri != null &&
          (uri.scheme == 'http' || uri.scheme == 'https') &&
          uri.host.isNotEmpty;
      if (!valid) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('反代地址格式无效，请输入有效的 http/https 网址')),
        );
        return;
      }
      await ref
          .read(settingsProvider.notifier)
          .setDoubanApiRoute(DoubanApiRoute.custom, customBaseUrl: normalized);
    }
    if (mounted) setState(() => _routeProbeText = null);
  }

  Future<void> _probeCurrentRoute() async {
    if (_probingRoute) return;
    final url = ref.read(settingsProvider).effectiveDoubanBaseUrl;
    setState(() {
      _probingRoute = true;
      _routeProbeText = '测速中...';
    });
    try {
      final ms = await ref.read(doubanApiProvider).probeApiRoute(url);
      if (!mounted) return;
      setState(() => _routeProbeText = '可用 · ${ms}ms');
    } catch (e) {
      if (!mounted) return;
      setState(() => _routeProbeText = '连接异常');
    } finally {
      if (mounted) setState(() => _probingRoute = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? DoubanColors.darkCard : DoubanColors.lightCard;

    Widget section(String title, List<Widget> children) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: isDark
                    ? DoubanColors.darkTextSecondary
                    : DoubanColors.lightTextSecondary,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(children: children),
            ),
          ),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '设置与线路',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          section('外观', [
            ListTile(
              leading: const Icon(Icons.brightness_6_outlined),
              title: const Text('深色模式'),
              trailing: DropdownButtonHideUnderline(
                child: DropdownButton<ThemeMode>(
                  value: settings.themeMode,
                  onChanged: (m) {
                    if (m != null) {
                      ref.read(settingsProvider.notifier).setThemeMode(m);
                    }
                  },
                  items: const [
                    DropdownMenuItem(
                      value: ThemeMode.system,
                      child: Text('跟随系统'),
                    ),
                    DropdownMenuItem(
                      value: ThemeMode.light,
                      child: Text('浅色'),
                    ),
                    DropdownMenuItem(
                      value: ThemeMode.dark,
                      child: Text('深色'),
                    ),
                  ],
                ),
              ),
            ),
          ]),
          section('更新与下载线路', [
            SwitchListTile(
              secondary: const Icon(Icons.update_rounded),
              title: const Text('启动时自动检查更新'),
              subtitle: const Text('打开应用约 2.6 秒后静默检查新版本'),
              value: settings.autoCheckUpdate,
              activeColor: DoubanColors.green,
              onChanged: (v) =>
                  ref.read(settingsProvider.notifier).setAutoCheckUpdate(v),
            ),
            const Divider(height: 1, indent: 52),
            ListTile(
              leading: const Icon(Icons.speed_rounded),
              title: const Text('GitHub 下载加速线路'),
              subtitle: Text(settings.downloadMirror.label),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _pickMirror,
            ),
            const Divider(height: 1, indent: 52),
            ListTile(
              leading: const Icon(Icons.system_update_rounded),
              title: const Text('立即检查更新'),
              subtitle: Text('当前版本 v$_version（支持应用内下载安装）'),
              trailing: _checkingUpdate
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.chevron_right_rounded),
              onTap: _checkUpdate,
            ),
          ]),
          section('豆瓣接口线路', [
            RadioListTile<DoubanApiRoute>(
              value: DoubanApiRoute.official,
              groupValue: settings.doubanApiRoute,
              activeColor: DoubanColors.green,
              title: const Text('豆瓣官方直连'),
              subtitle: const Text('m.douban.com/rexxar/api/v2'),
              onChanged: (r) {
                if (r != null) {
                  ref.read(settingsProvider.notifier).setDoubanApiRoute(r);
                  setState(() => _routeProbeText = null);
                }
              },
            ),
            const Divider(height: 1, indent: 52),
            RadioListTile<DoubanApiRoute>(
              value: DoubanApiRoute.custom,
              groupValue: settings.doubanApiRoute,
              activeColor: DoubanColors.green,
              title: const Text('自定义反代线路'),
              subtitle: Text(
                settings.customApiBaseUrl.isNotEmpty
                    ? settings.customApiBaseUrl
                    : '点击右侧按钮配置地址',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              secondary: IconButton(
                icon: const Icon(Icons.edit_outlined),
                onPressed: _editCustomApiRoute,
              ),
              onChanged: (r) {
                if (r != null) {
                  if (settings.customApiBaseUrl.isEmpty) {
                    _editCustomApiRoute();
                  } else {
                    ref.read(settingsProvider.notifier).setDoubanApiRoute(r);
                    setState(() => _routeProbeText = null);
                  }
                }
              },
            ),
            const Divider(height: 1, indent: 52),
            ListTile(
              leading: const Icon(Icons.network_check_rounded),
              title: const Text('测试当前豆瓣线路'),
              subtitle: _routeProbeText != null ? Text(_routeProbeText!) : null,
              trailing: _probingRoute
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text(
                      '测速',
                      style: TextStyle(
                        color: DoubanColors.green,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
              onTap: _probeCurrentRoute,
            ),
          ]),
          section('数据与备份', [
            ListTile(
              leading: const Icon(Icons.cloud_sync_outlined),
              title: const Text('账号与设置备份 / WebDAV'),
              subtitle: const Text('本地 JSON 导入导出、坚果云 / NAS 云端同步'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(
                ParallaxPageRoute(builder: (_) => const BackupRestorePage()),
              ),
            ),
            const Divider(height: 1, indent: 52),
            ListTile(
              leading: const Icon(Icons.cleaning_services_outlined),
              title: const Text('清理图片缓存'),
              onTap: () {
                PaintingBinding.instance.imageCache.clear();
                PaintingBinding.instance.imageCache.clearLiveImages();
                ref.read(pageCacheProvider).clearSubjectMemoryCache();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已清理图片与页面内存缓存')),
                );
              },
            ),
          ]),
          section('诊断与关于', [
            ListTile(
              leading: const Icon(Icons.article_outlined),
              title: const Text('运行日志'),
              subtitle: const Text('自动脱敏 Cookie 与凭证，便于排障'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(
                ParallaxPageRoute(builder: (_) => const LogsPage()),
              ),
            ),
            const Divider(height: 1, indent: 52),
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('关于豆瓣酱'),
              subtitle: Text('v$_version · celestial520/doubanjiang'),
              trailing: const Icon(Icons.open_in_new_rounded, size: 18),
              onTap: () => launchUrl(
                Uri.parse(kGithubRepoUrl),
                mode: LaunchMode.externalApplication,
              ),
            ),
          ]),
        ],
      ),
    );
  }
}

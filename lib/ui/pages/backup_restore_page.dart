import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_logger.dart';
import '../../core/theme.dart';
import '../../core/ui_motion.dart';
import '../../providers/app_providers.dart';
import '../../services/backup_service.dart';
import '../../services/webdav_service.dart';

class BackupRestorePage extends ConsumerStatefulWidget {
  const BackupRestorePage({super.key});

  @override
  ConsumerState<BackupRestorePage> createState() => _BackupRestorePageState();
}

class _BackupRestorePageState extends ConsumerState<BackupRestorePage> {
  bool _includeCredentials = true;
  bool _busy = false;
  bool _obscurePassword = true;

  final _urlCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _dirCtrl = TextEditingController(text: 'DoubanJiang');
  final _fileCtrl = TextEditingController(text: 'doubanjiang_backup.json');

  @override
  void initState() {
    super.initState();
    _loadWebDav();
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _dirCtrl.dispose();
    _fileCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadWebDav() async {
    final prefs = await SharedPreferences.getInstance();
    final cfg = WebDavConfig.load(prefs);
    if (!mounted) return;
    setState(() {
      _urlCtrl.text = cfg.url;
      _userCtrl.text = cfg.username;
      _passCtrl.text = cfg.password;
      _dirCtrl.text = cfg.remoteDir;
      _fileCtrl.text = cfg.fileName;
    });
  }

  WebDavConfig _currentWebDavConfig() => WebDavConfig(
    url: _urlCtrl.text.trim(),
    username: _userCtrl.text.trim(),
    password: _passCtrl.text,
    remoteDir: _dirCtrl.text.trim().isEmpty ? 'DoubanJiang' : _dirCtrl.text.trim(),
    fileName: _fileCtrl.text.trim().isEmpty
        ? 'doubanjiang_backup.json'
        : _fileCtrl.text.trim(),
  );

  Future<void> _saveWebDavConfig({bool showToast = true}) async {
    final prefs = await SharedPreferences.getInstance();
    await _currentWebDavConfig().save(prefs);
    if (showToast && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已保存 WebDAV 配置')),
      );
    }
  }

  String _buildBackupJson() {
    return BackupService.encodeBackupJson(
      settings: ref.read(settingsProvider),
      searchHistory: ref.read(searchHistoryProvider),
      user: ref.read(authProvider),
      includeCredentials: _includeCredentials,
    );
  }

  Future<void> _applyParsedBackup(ParsedBackupPayload payload) async {
    if (payload.settings != null) {
      await ref
          .read(settingsProvider.notifier)
          .applyRestoredSettings(payload.settings!);
    }
    if (payload.searchHistory.isNotEmpty) {
      await ref
          .read(searchHistoryProvider.notifier)
          .replaceAll(payload.searchHistory);
    }
    if (_includeCredentials && payload.account != null) {
      await ref.read(authProvider.notifier).restoreUser(payload.account!);
      ref.read(pageCacheProvider).clearSubjectMemoryCache();
    }
    final summary =
        '已恢复：设置${payload.settings != null ? '✓' : '—'} · 搜索历史 ${payload.searchHistory.length} 条 · 账号${_includeCredentials && payload.account != null ? '(${payload.account!.uid})' : '未覆盖'}';
    AppLogger.instance.info('Backup', summary);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(summary)));
    }
  }

  Future<void> _exportLocal() async {
    setState(() => _busy = true);
    try {
      final jsonStr = _buildBackupJson();
      final ok = await BackupService.saveJsonToSystem(content: jsonStr);
      if (mounted && ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已导出备份文件')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导出失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareLocal() async {
    setState(() => _busy = true);
    try {
      final jsonStr = _buildBackupJson();
      await BackupService.shareJsonFile(content: jsonStr);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('分享失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importLocal() async {
    setState(() => _busy = true);
    try {
      final content = await BackupService.pickJsonFromSystem();
      if (content == null || content.isEmpty) return;
      final parsed = BackupService.parseBackupJson(content);
      await _applyParsedBackup(parsed);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导入失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportClipboard() async {
    final jsonStr = _buildBackupJson();
    await Clipboard.setData(ClipboardData(text: jsonStr));
    AppLogger.instance.info('Backup', '已导出备份至剪贴板');
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已复制备份 JSON 到剪贴板')),
      );
    }
  }

  Future<void> _importClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text?.trim() ?? '';
    if (raw.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('剪贴板为空，请先复制备份内容')),
        );
      }
      return;
    }

    ParsedBackupPayload parsed;
    try {
      parsed = BackupService.parseBackupJson(raw);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('剪贴板内容无效：$e')),
        );
      }
      return;
    }

    if (!mounted) return;
    final exportedAtText = parsed.exportedAt.trim();
    final settingsSummary =
        parsed.settings != null ? '将恢复主题、更新与线路设置' : '无设置项';
    final historySummary = '${parsed.searchHistory.length} 条';
    final accountSummary = (_includeCredentials && parsed.account != null)
        ? '将恢复账号：${parsed.account!.name} (${parsed.account!.uid})'
        : '不覆盖当前账号';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认从剪贴板恢复'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (exportedAtText.isNotEmpty) ...[
              Text('导出时间：$exportedAtText', style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 6),
            ],
            Text('设置项：$settingsSummary', style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 6),
            Text('搜索历史：$historySummary', style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 6),
            Text('账号信息：$accountSummary', style: const TextStyle(fontSize: 13)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: DoubanColors.green,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认恢复'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await _applyParsedBackup(parsed);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('恢复失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _testWebDav() async {
    setState(() => _busy = true);
    try {
      await _saveWebDavConfig(showToast: false);
      await ref.read(webDavServiceProvider).testConnection(_currentWebDavConfig());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('WebDAV 连接成功')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _uploadWebDav() async {
    setState(() => _busy = true);
    try {
      await _saveWebDavConfig(showToast: false);
      final url = await ref
          .read(webDavServiceProvider)
          .uploadBackup(_currentWebDavConfig(), _buildBackupJson());
      AppLogger.instance.info('WebDAV', '上传备份成功: $url');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已上传备份到 WebDAV')),
        );
      }
    } catch (e) {
      AppLogger.instance.warn('WebDAV', '上传备份失败', detail: e.toString());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreWebDav() async {
    setState(() => _busy = true);
    try {
      await _saveWebDavConfig(showToast: false);
      final content = await ref
          .read(webDavServiceProvider)
          .downloadBackup(_currentWebDavConfig());
      final parsed = BackupService.parseBackupJson(content);
      await _applyParsedBackup(parsed);
    } catch (e) {
      AppLogger.instance.warn('WebDAV', '恢复备份失败', detail: e.toString());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? DoubanColors.darkCard : DoubanColors.lightCard;
    final user = ref.watch(authProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '备份与恢复',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '本地备份（JSON）',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  '支持备份外观、自动更新、镜像线路、豆瓣线路、搜索历史及可选的账号 Cookie。WebDAV 密码仅保存在本机，绝不会写入备份文件。',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey.shade500),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('包含豆瓣账号与 Cookie'),
                  subtitle: Text(
                    user != null
                        ? '当前已登录：${user.name} (${user.uid})'
                        : '当前未登录账号',
                  ),
                  value: _includeCredentials,
                  activeColor: DoubanColors.green,
                  onChanged: (v) => setState(() => _includeCredentials = v),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    PressScale(
                      style: AppPress.pill,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: DoubanColors.green,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: _busy ? null : _exportLocal,
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: const Text('导出到本机'),
                      ),
                    ),
                    PressScale(
                      style: AppPress.pill,
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _shareLocal,
                        icon: const Icon(Icons.share_rounded, size: 18),
                        label: const Text('分享文件'),
                      ),
                    ),
                    PressScale(
                      style: AppPress.pill,
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _importLocal,
                        icon: const Icon(Icons.upload_file_rounded, size: 18),
                        label: const Text('从本机恢复'),
                      ),
                    ),
                    PressScale(
                      style: AppPress.pill,
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _exportClipboard,
                        icon: const Icon(Icons.content_copy_rounded, size: 18),
                        label: const Text('导出至剪贴板'),
                      ),
                    ),
                    PressScale(
                      style: AppPress.pill,
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _importClipboard,
                        icon: const Icon(Icons.content_paste_go_rounded, size: 18),
                        label: const Text('从剪贴板导入'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'WebDAV 云端备份',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  '兼容坚果云 / Alist / OpenList / 绿联 NAS',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey.shade500),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _urlCtrl,
                  decoration: const InputDecoration(
                    labelText: '服务器地址',
                    hintText: 'https://dav.jianguoyun.com/dav/',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _userCtrl,
                  decoration: const InputDecoration(
                    labelText: '用户名',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _passCtrl,
                  obscureText: _obscurePassword,
                  decoration: InputDecoration(
                    labelText: '应用密码 / 密码',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                      onPressed: () => setState(
                        () => _obscurePassword = !_obscurePassword,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _dirCtrl,
                        decoration: const InputDecoration(
                          labelText: '远端目录',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _fileCtrl,
                        decoration: const InputDecoration(
                          labelText: '备份文件名',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: _busy ? null : _saveWebDavConfig,
                      child: const Text('保存配置'),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : _testWebDav,
                      child: const Text('测试连接'),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: DoubanColors.green,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _busy ? null : _uploadWebDav,
                      icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                      label: const Text('上传备份'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _restoreWebDav,
                      icon: const Icon(Icons.cloud_download_outlined, size: 18),
                      label: const Text('从云端恢复'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            ),
        ],
      ),
    );
  }
}

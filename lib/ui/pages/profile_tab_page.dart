import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/page_transitions.dart';
import '../../core/theme.dart';
import '../../core/ui_motion.dart';
import '../../models/douban_models.dart';
import '../../providers/app_providers.dart';
import '../../services/douban_api.dart';
import '../../services/page_cache_service.dart';
import '../../widgets/douban_widgets.dart';
import '../../widgets/in_app_update_dialog.dart';
import 'backup_restore_page.dart';
import 'login_webview_page.dart';
import 'logs_page.dart';
import 'settings_page.dart';
import 'subject_detail_page.dart';

class ProfileTabPage extends ConsumerStatefulWidget {
  const ProfileTabPage({super.key});

  @override
  ConsumerState<ProfileTabPage> createState() => _ProfileTabPageState();
}

class _ProfileTabPageState extends ConsumerState<ProfileTabPage> {
  String _type = 'movie';
  String _status = 'done';
  bool _loadingInterests = false;
  List<UserInterest> _interests = const [];
  int _total = 0;
  String? _loadedKey;
  String _version = '0.2.0';
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    final user = ref.read(authProvider);
    if (user != null) {
      final key = '${user.uid}_${_type}_$_status';
      final cached = ref.read(pageCacheProvider).getProfileInterests(key);
      if (cached != null && cached.items.isNotEmpty) {
        _interests = cached.items;
        _total = cached.total;
      }
    }
    PackageInfo.fromPlatform().then((info) {
      if (mounted) setState(() => _version = info.version);
    }).catchError((_) {});
  }

  void _precachePosters(List<UserInterest> items) {
    if (!mounted) return;
    var count = 0;
    for (final it in items) {
      final url = it.subject?.thumbCoverUrl ?? '';
      if (url.isEmpty) continue;
      unawaited(
        precacheImage(
          CachedNetworkImageProvider(url, headers: DoubanApi.imageHeaders),
          context,
        ).catchError((_) {}),
      );
      if (++count >= 8) break;
    }
  }

  Future<void> _ensureInterests(DoubanUser user, {bool force = false}) async {
    final key = '${user.uid}_${_type}_$_status';
    if (!force && _loadedKey == key) return;
    final switching = _loadedKey != key;
    _loadedKey = key;
    final cache = ref.read(pageCacheProvider);
    final cached = cache.getProfileInterests(key);
    setState(() {
      if (cached != null) {
        _interests = cached.items;
        _total = cached.total;
        _loadingInterests = false;
      } else {
        _loadingInterests = true;
        if (switching) {
          _interests = const [];
          _total = 0;
        }
      }
    });
    try {
      final (list, total) = await ref.read(doubanApiProvider).fetchUserInterests(
            user.uid,
            type: _type,
            status: _status,
            count: 24,
          );
      if (!mounted || _loadedKey != key) return;
      unawaited(
        cache.saveProfileInterests(
          key,
          ProfileInterestsCacheEntry(
            items: list,
            total: total,
            savedAt: DateTime.now(),
          ),
        ),
      );
      setState(() {
        _interests = list;
        _total = total;
        _loadingInterests = false;
      });
      _precachePosters(list);
    } catch (_) {
      if (!mounted || _loadedKey != key) return;
      if (cached == null) _loadedKey = null;
      setState(() => _loadingInterests = false);
    }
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
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('检查更新失败，请稍后重试')),
        );
      }
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (user != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(authProvider.notifier).refreshProfileIfNeeded();
        _ensureInterests(user);
      });
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '我的',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        actions: [
          PressScale(
            style: AppPress.icon,
            child: IconButton(
              tooltip: '设置与线路',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => Navigator.of(context).push(
                ParallaxPageRoute(builder: (_) => const SettingsPage()),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? DoubanColors.darkCard : DoubanColors.lightCard,
                borderRadius: BorderRadius.circular(16),
              ),
              child: user == null
                  ? Row(
                      children: [
                        Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            color: DoubanColors.green.withValues(alpha: 0.14),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.person_rounded,
                            size: 30,
                            color: DoubanColors.green,
                          ),
                        ),
                        const SizedBox(width: 14),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '登录豆瓣账号',
                                style: TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              SizedBox(height: 3),
                              Text(
                                '同步想看 / 在看 / 看过与星级评分',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ),
                        PressScale(
                          style: AppPress.pill,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: DoubanColors.green,
                              foregroundColor: Colors.white,
                            ),
                            onPressed: () async {
                              await Navigator.of(context).push(
                                ParallaxPageRoute(
                                  builder: (_) => const LoginWebViewPage(),
                                ),
                              );
                            },
                            child: const Text('登录'),
                          ),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        DoubanAvatar(
                          url: user.avatar,
                          radius: 28,
                          fallbackName: user.name,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                user.name,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'ID: ${user.uid}${user.locName.isNotEmpty ? ' · ${user.locName}' : ''}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: Colors.grey.shade500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            await ref.read(authProvider.notifier).signOut();
                            ref.read(pageCacheProvider)
                              ..clearSubjectMemoryCache()
                              ..clearProfileInterests();
                            if (!mounted) return;
                            setState(() {
                              _interests = const [];
                              _total = 0;
                              _loadedKey = null;
                            });
                          },
                          child: const Text(
                            '退出',
                            style: TextStyle(color: Colors.redAccent),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
          if (user != null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  const Text(
                    '我的影视',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'movie', label: Text('电影')),
                      ButtonSegment(value: 'tv', label: Text('剧集')),
                    ],
                    selected: {_type},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) {
                      setState(() => _type = s.first);
                      _ensureInterests(user, force: true);
                    },
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Row(
                children: [
                  for (final opt in const [
                    ('done', '看过'),
                    ('doing', '在看'),
                    ('wish', '想看'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(
                          _status == opt.$1 && _total > 0
                              ? '${opt.$2} ($_total)'
                              : opt.$2,
                        ),
                        selected: _status == opt.$1,
                        showCheckmark: false,
                        side: BorderSide.none,
                        selectedColor:
                            DoubanColors.green.withValues(alpha: 0.16),
                        onSelected: (_) {
                          setState(() => _status = opt.$1);
                          _ensureInterests(user, force: true);
                        },
                      ),
                    ),
                ],
              ),
            ),
            if (_loadingInterests)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (_interests.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    '这里还没有标记过内容',
                    style: TextStyle(color: Colors.grey.shade500),
                  ),
                ),
              )
            else
              SizedBox(
                height: 214,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  scrollDirection: Axis.horizontal,
                  cacheExtent: 600,
                  itemCount: _interests.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (_, idx) {
                    final it = _interests[idx];
                    final s = it.subject;
                    if (s == null) return const SizedBox.shrink();
                    return SizedBox(
                      width: 112,
                      child: PosterGridCard(
                        item: s,
                        subtitle: it.rating > 0
                            ? '我的评分 ${it.rating}★'
                            : it.createTime.split(' ').first,
                        onTap: () => Navigator.of(context).push(
                          ParallaxPageRoute(
                            builder: (_) => SubjectDetailPage(
                              subjectId: s.id,
                              subjectType: s.effectiveType,
                              initialItem: s,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 20, 16, 8),
            child: Text(
              '功能与设置',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Material(
              color: isDark ? DoubanColors.darkCard : DoubanColors.lightCard,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.settings_outlined),
                    title: const Text('设置与线路'),
                    subtitle: const Text('主题、启动更新、11 条镜像线路与豆瓣反代'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      ParallaxPageRoute(builder: (_) => const SettingsPage()),
                    ),
                  ),
                  const Divider(height: 1, indent: 52),
                  ListTile(
                    leading: const Icon(Icons.cloud_sync_outlined),
                    title: const Text('账号与设置备份 / WebDAV'),
                    subtitle: const Text('本地 JSON 导入导出、坚果云 / Alist / NAS'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      ParallaxPageRoute(
                        builder: (_) => const BackupRestorePage(),
                      ),
                    ),
                  ),
                  const Divider(height: 1, indent: 52),
                  ListTile(
                    leading: const Icon(Icons.system_update_rounded),
                    title: const Text('检查更新'),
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
                  const Divider(height: 1, indent: 52),
                  ListTile(
                    leading: const Icon(Icons.article_outlined),
                    title: const Text('运行日志'),
                    subtitle: const Text('自动脱敏 Cookie 与凭证'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      ParallaxPageRoute(builder: (_) => const LogsPage()),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

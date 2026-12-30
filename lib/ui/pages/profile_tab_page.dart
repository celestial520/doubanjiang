import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/page_transitions.dart';
import '../../core/theme.dart';
import '../../core/ui_motion.dart';
import '../../models/douban_models.dart';
import '../../providers/app_providers.dart';
import '../../services/douban_api.dart';
import '../../widgets/douban_widgets.dart';
import 'login_webview_page.dart';
import 'subject_detail_page.dart';

class ProfileTabPage extends ConsumerStatefulWidget {
  const ProfileTabPage({super.key});

  @override
  ConsumerState<ProfileTabPage> createState() => _ProfileTabPageState();
}

class _ProfileTabPageState extends ConsumerState<ProfileTabPage> {
  String _type = 'movie'; // 'movie' | 'tv'
  String _status = 'done'; // 'wish' | 'doing' | 'done'
  bool _loadingInterests = false;
  List<UserInterest> _interests = const [];
  int _total = 0;
  String? _loadedKey;
  String _version = '0.1.0';
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((info) {
      if (mounted) setState(() => _version = info.version);
    }).catchError((_) {});
  }

  Future<void> _ensureInterests(DoubanUser user, {bool force = false}) async {
    final key = '${user.uid}_${_type}_$_status';
    if (!force && _loadedKey == key) return;
    _loadedKey = key;
    setState(() => _loadingInterests = true);
    try {
      final (list, total) = await ref.read(doubanApiProvider).fetchUserInterests(
            user.uid,
            type: _type,
            status: _status,
            count: 24,
          );
      if (!mounted || _loadedKey != key) return;
      setState(() {
        _interests = list;
        _total = total;
        _loadingInterests = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingInterests = false);
    }
  }

  Future<void> _checkUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      final rel = await ref.read(doubanApiProvider).checkLatestGithubRelease();
      if (!mounted) return;
      if (rel == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('暂未获取到版本信息')),
        );
        return;
      }
      final remote = rel.tagName.replaceFirst(RegExp(r'^v'), '');
      if (remote == _version) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('当前已是最新版本 v$_version')),
        );
      } else {
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('发现新版本 ${rel.tagName}'),
            content: Text(
              rel.body.isNotEmpty ? rel.body : '点击前往 GitHub 下载最新安装包。',
              maxLines: 10,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('稍后'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: DoubanColors.green),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  launchUrl(
                    Uri.parse(rel.htmlUrl),
                    mode: LaunchMode.externalApplication,
                  );
                },
                child: const Text('前往下载'),
              ),
            ],
          ),
        );
      }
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
    final themeMode = ref.watch(themeModeProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (user != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _ensureInterests(user));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '我的',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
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
                        CircleAvatar(
                          radius: 28,
                          backgroundColor: Colors.grey.shade300,
                          backgroundImage: user.avatar.isNotEmpty
                              ? NetworkImage(
                                  user.avatar,
                                  headers: DoubanApi.imageHeaders,
                                )
                              : null,
                          child: user.avatar.isEmpty
                              ? const Icon(Icons.person_rounded, size: 28)
                              : null,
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
              '外观与关于',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              decoration: BoxDecoration(
                color: isDark ? DoubanColors.darkCard : DoubanColors.lightCard,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.brightness_6_outlined),
                    title: const Text('深色模式'),
                    trailing: DropdownButtonHideUnderline(
                      child: DropdownButton<ThemeMode>(
                        value: themeMode,
                        onChanged: (m) {
                          if (m != null) {
                            ref.read(themeModeProvider.notifier).setMode(m);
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
                  const Divider(height: 1, indent: 52),
                  ListTile(
                    leading: const Icon(Icons.cleaning_services_outlined),
                    title: const Text('清理图片缓存'),
                    onTap: () {
                      PaintingBinding.instance.imageCache.clear();
                      PaintingBinding.instance.imageCache.clearLiveImages();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已清理内存图片缓存')),
                      );
                    },
                  ),
                  const Divider(height: 1, indent: 52),
                  ListTile(
                    leading: const Icon(Icons.system_update_rounded),
                    title: const Text('检查更新'),
                    subtitle: Text('当前版本 v$_version'),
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
                    leading: const Icon(Icons.info_outline_rounded),
                    title: const Text('关于豆瓣酱'),
                    subtitle: const Text('Flutter + Material 3 · 复用 NGA 动效'),
                    onTap: () => launchUrl(
                      Uri.parse('https://github.com/celestial520/doubanjiang'),
                      mode: LaunchMode.externalApplication,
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

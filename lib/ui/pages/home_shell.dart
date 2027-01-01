import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/theme.dart';
import '../../providers/app_providers.dart';
import '../../services/douban_api.dart';
import '../../services/page_cache_service.dart';
import '../../widgets/in_app_update_dialog.dart';
import 'movie_tab_page.dart';
import 'profile_tab_page.dart';
import 'rank_tab_page.dart';
import 'tv_tab_page.dart';

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell>
    with SingleTickerProviderStateMixin {
  int _selectedIndex = 0;

  static bool _startupTasksDone = false;

  late final AnimationController _tabAnimCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    value: 1.0,
  );

  final List<Widget?> _mountedPages = List<Widget?>.filled(4, null);
  Timer? _updateCheckTimer;
  Timer? _prewarmTimer;

  Widget _buildTabPage(int index) {
    final Widget page = switch (index) {
      0 => MovieTabPage(onSwitchToRankTab: () => _selectTab(2)),
      1 => const TvTabPage(),
      2 => const RankTabPage(),
      _ => const ProfileTabPage(),
    };
    return RepaintBoundary(child: page);
  }

  @override
  void initState() {
    super.initState();
    _mountedPages[0] = _buildTabPage(0);
    if (!_startupTasksDone) {
      _startupTasksDone = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scheduleStartupUpdateCheck();
        _scheduleTabPrewarm();
      });
    }
  }

  @override
  void dispose() {
    _updateCheckTimer?.cancel();
    _prewarmTimer?.cancel();
    _tabAnimCtrl.dispose();
    super.dispose();
  }

  void _scheduleTabPrewarm() {
    _prewarmTimer = Timer(const Duration(milliseconds: 1500), () {
      if (!mounted) return;
      final api = ref.read(doubanApiProvider);
      // Quietly prime TV & Rank API memory caches so switching tabs feels instant.
      unawaited(api.fetchTvModules().then((_) {}).catchError((_) {}));
      unawaited(api.fetchCollection('tv_hot', count: 6).then((_) {}).catchError((_) {}));

      // Also warm up Profile tab's default "movie:done" list & first 6 posters
      // so tapping "我的" renders posters immediately without waiting.
      final user = ref.read(authProvider);
      if (user != null) {
        final cache = ref.read(pageCacheProvider);
        final key = '${user.uid}_movie_done';
        final existing = cache.getProfileInterests(key);
        if (existing != null && existing.items.isNotEmpty) {
          _precacheProfilePosters(existing.items);
        }
        unawaited(
          api
              .fetchUserInterests(
                user.uid,
                type: 'movie',
                status: 'done',
                count: 24,
              )
              .then((res) {
            final (items, total) = res;
            if (items.isNotEmpty) {
              unawaited(
                cache.saveProfileInterests(
                  key,
                  ProfileInterestsCacheEntry(
                    items: items,
                    total: total,
                    savedAt: DateTime.now(),
                  ),
                ),
              );
              _precacheProfilePosters(items);
            }
          }).catchError((_) {}),
        );
      }
    });
  }

  void _precacheProfilePosters(List<dynamic> items) {
    if (!mounted) return;
    var count = 0;
    for (final it in items) {
      final url = (it.subject?.thumbCoverUrl as String?) ?? '';
      if (url.isEmpty) continue;
      unawaited(
        precacheImage(
          CachedNetworkImageProvider(url, headers: DoubanApi.imageHeaders),
          context,
        ).catchError((_) {}),
      );
      if (++count >= 6) break;
    }
  }

  void _selectTab(int index) {
    if (index == _selectedIndex) return;
    setState(() {
      _selectedIndex = index;
      _mountedPages[index] ??= _buildTabPage(index);
    });
    _tabAnimCtrl.forward(from: 0.0);
  }

  void _scheduleStartupUpdateCheck() {
    _updateCheckTimer = Timer(const Duration(milliseconds: 2600), () {
      if (!mounted) return;
      if (!ref.read(settingsProvider).autoCheckUpdate) return;
      _silentCheckUpdate();
    });
  }

  Future<void> _silentCheckUpdate() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      final result =
          await ref.read(updateRepositoryProvider).checkForUpdate(info.version);
      if (!mounted || !result.hasUpdate) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => InAppUpdateDialog(
          currentVersion: result.currentVersion,
          release: result.latestRelease,
        ),
      );
    } catch (_) {
      // 静默失败，不打扰启动流程。
    }
  }

  @override
  Widget build(BuildContext context) {
    final useRail = MediaQuery.sizeOf(context).width >= 600;

    return Scaffold(
      body: Row(
        children: [
          if (useRail) ...[
            NavigationRail(
              selectedIndex: _selectedIndex,
              onDestinationSelected: _selectTab,
              labelType: NavigationRailLabelType.all,
              leading: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: CircleAvatar(
                  backgroundColor: DoubanColors.green.withValues(alpha: 0.16),
                  child: const Text(
                    '豆',
                    style: TextStyle(
                      color: DoubanColors.green,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
              destinations: const [
                NavigationRailDestination(
                  icon: Icon(Icons.movie_outlined),
                  selectedIcon: Icon(Icons.movie_rounded),
                  label: Text('电影'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.tv_outlined),
                  selectedIcon: Icon(Icons.tv_rounded),
                  label: Text('电视'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.leaderboard_outlined),
                  selectedIcon: Icon(Icons.leaderboard_rounded),
                  label: Text('榜单'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.person_outline_rounded),
                  selectedIcon: Icon(Icons.person_rounded),
                  label: Text('我的'),
                ),
              ],
            ),
            const VerticalDivider(width: 1, thickness: 1),
          ],
          Expanded(
            child: AnimatedBuilder(
              animation: _tabAnimCtrl,
              child: IndexedStack(
                index: _selectedIndex,
                children: [
                  for (final page in _mountedPages)
                    page ?? const SizedBox.shrink(),
                ],
              ),
              builder: (context, child) {
                final scale = _tabAnimCtrl.value == 1.0
                    ? 1.0
                    : 0.988 +
                        0.012 *
                            Curves.fastOutSlowIn.transform(_tabAnimCtrl.value);
                return Transform.scale(
                  scale: scale,
                  alignment: Alignment.center,
                  child: child,
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: useRail
          ? null
          : NavigationBar(
              selectedIndex: _selectedIndex,
              onDestinationSelected: _selectTab,
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.movie_outlined),
                  selectedIcon: Icon(Icons.movie_rounded),
                  label: '电影',
                ),
                NavigationDestination(
                  icon: Icon(Icons.tv_outlined),
                  selectedIcon: Icon(Icons.tv_rounded),
                  label: '电视',
                ),
                NavigationDestination(
                  icon: Icon(Icons.leaderboard_outlined),
                  selectedIcon: Icon(Icons.leaderboard_rounded),
                  label: '榜单',
                ),
                NavigationDestination(
                  icon: Icon(Icons.person_outline_rounded),
                  selectedIcon: Icon(Icons.person_rounded),
                  label: '我的',
                ),
              ],
            ),
    );
  }
}

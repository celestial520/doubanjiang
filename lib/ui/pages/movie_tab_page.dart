import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/page_transitions.dart';
import '../../core/theme.dart';
import '../../core/ui_motion.dart';
import '../../models/douban_models.dart';
import '../../providers/app_providers.dart';
import '../../providers/user_interests_provider.dart';
import '../../services/page_cache_service.dart';
import '../../widgets/douban_widgets.dart';
import 'collection_detail_page.dart';
import 'search_page.dart';
import 'subject_detail_page.dart';

class MovieTabPage extends ConsumerStatefulWidget {
  const MovieTabPage({super.key, this.onSwitchToRankTab});

  final VoidCallback? onSwitchToRankTab;

  @override
  ConsumerState<MovieTabPage> createState() => _MovieTabPageState();
}

class _MovieTabPageState extends ConsumerState<MovieTabPage> {
  bool _loading = true;
  String? _error;

  List<SubjectItem> _showing = const [];
  int _showingTotal = 0;
  List<SubjectItem> _hot = const [];
  int _hotTotal = 0;
  List<SubjectItem> _soon = const [];
  int _soonTotal = 0;
  List<RankBoard> _rankBoards = const [];
  List<RankBoard> _chartBoards = const [];

  @override
  void initState() {
    super.initState();
    final cached = ref.read(pageCacheProvider).loadMovieHomeSync();
    if (cached != null) {
      _applySnapshot(cached);
      _loading = false;
    }
    _loadData();
  }

  void _applySnapshot(MovieHomeSnapshot snap) {
    _showing = snap.showing;
    _showingTotal = snap.showingTotal;
    _hot = snap.hot;
    _hotTotal = snap.hotTotal;
    _soon = snap.soon;
    _soonTotal = snap.soonTotal;
    _rankBoards = snap.rankBoards;
    _chartBoards = snap.chartBoards;
  }

  bool get _hasAnyData =>
      _showing.isNotEmpty ||
      _hot.isNotEmpty ||
      _soon.isNotEmpty ||
      _rankBoards.isNotEmpty;

  Future<void> _loadData() async {
    final api = ref.read(doubanApiProvider);
    final cache = ref.read(pageCacheProvider);
    final interests = ref.read(userInterestsProvider.notifier);

    if (!_hasAnyData) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else {
      _error = null;
    }

    int failed = 0;
    final tasks = <Future<void>>[
      api.fetchCollection('movie_showing', count: 6).then((res) {
        if (!mounted) return;
        interests.recordFromSubjects(res.items);
        setState(() {
          _showing = res.items;
          _showingTotal = res.total;
          _loading = false;
          _error = null;
        });
      }).catchError((_) {
        failed++;
      }),
      api.fetchCollection('movie_hot_gaia', count: 6).then((res) {
        if (!mounted) return;
        interests.recordFromSubjects(res.items);
        setState(() {
          _hot = res.items;
          _hotTotal = res.total;
          _loading = false;
          _error = null;
        });
      }).catchError((_) {
        failed++;
      }),
      api.fetchCollection('movie_soon', count: 10).then((res) {
        if (!mounted) return;
        interests.recordFromSubjects(res.items);
        setState(() {
          _soon = res.items;
          _soonTotal = res.total;
          _loading = false;
          _error = null;
        });
      }).catchError((_) {
        failed++;
      }),
      api.fetchMovieModules().then((modules) {
        if (!mounted) return;
        setState(() {
          _rankBoards = modules.rankBoards;
          _chartBoards = modules.chartBoards;
          _loading = false;
          _error = null;
        });
      }).catchError((_) {
        failed++;
      }),
    ];

    await Future.wait(tasks);
    if (!mounted) return;

    if (_hasAnyData) {
      unawaited(
        cache.saveMovieHome(
          MovieHomeSnapshot(
            showing: _showing,
            showingTotal: _showingTotal,
            hot: _hot,
            hotTotal: _hotTotal,
            soon: _soon,
            soonTotal: _soonTotal,
            rankBoards: _rankBoards,
            chartBoards: _chartBoards,
          ),
        ),
      );
      if (_loading) setState(() => _loading = false);
    } else if (failed >= tasks.length) {
      setState(() {
        _error = '加载电影首页失败，请检查网络连接';
        _loading = false;
      });
    }
  }

  void _openSearch() {
    Navigator.of(context).push(
      ParallaxPageRoute(builder: (_) => const SearchPage()),
    );
  }

  void _openCollection(String id, String title, {bool showRank = false}) {
    Navigator.of(context).push(
      ParallaxPageRoute(
        builder: (_) => CollectionDetailPage(
          collectionId: id,
          title: title,
          showRank: showRank,
        ),
      ),
    );
  }

  void _openSubject(SubjectItem item) {
    Navigator.of(context).push(
      ParallaxPageRoute(
        builder: (_) => SubjectDetailPage(
          subjectId: item.id,
          subjectType: item.effectiveType,
          initialItem: item,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: SearchEntryBar(
          onTap: _openSearch,
          hintText: '搜索电影 / 电视剧 / 综艺',
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: PressScale(
              style: AppPress.icon,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: DoubanColors.green.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  '豆瓣酱',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: DoubanColors.green,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && !_hasAnyData
              ? ErrorRetryView(message: _error!, onRetry: _loadData)
              : RefreshIndicator(
                  color: DoubanColors.green,
                  onRefresh: _loadData,
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      const SizedBox(height: 6),
                      _QuickEntriesRow(
                        onFind: _openSearch,
                        onWeekly: () => _openCollection(
                          'movie_weekly_best',
                          '一周口碑电影榜',
                          showRank: true,
                        ),
                        onSoon: () => _openCollection('movie_soon', '即将上映'),
                        onTop250: () => _openCollection(
                          'movie_top250',
                          '豆瓣电影 Top250',
                          showRank: true,
                        ),
                      ),
                      if (_showing.isNotEmpty) ...[
                        SectionHeader(
                          title: '影院热映',
                          moreLabel: _showingTotal > 0 ? '全部 $_showingTotal' : '全部',
                          onMore: () => _openCollection('movie_showing', '影院热映'),
                        ),
                        _PosterGrid3(items: _showing, onTap: _openSubject),
                      ],
                      if (_hot.isNotEmpty) ...[
                        SectionHeader(
                          title: '豆瓣热门',
                          moreLabel: _hotTotal > 0 ? '全部 $_hotTotal' : '全部',
                          onMore: () => _openCollection('movie_hot_gaia', '豆瓣热门'),
                        ),
                        _PosterGrid3(items: _hot, onTap: _openSubject),
                      ],
                      if (_soon.isNotEmpty) ...[
                        SectionHeader(
                          title: '即将上映',
                          moreLabel: _soonTotal > 0 ? '全部 $_soonTotal' : '全部',
                          onMore: () => _openCollection('movie_soon', '即将上映'),
                        ),
                        SizedBox(
                          height: 214,
                          child: ListView.separated(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            scrollDirection: Axis.horizontal,
                            itemCount: _soon.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 10),
                            itemBuilder: (_, idx) {
                              final item = _soon[idx];
                              final sub = item.releaseDate.isNotEmpty
                                  ? item.releaseDate
                                  : (item.wishCount > 0
                                      ? '${formatCount(item.wishCount)}人想看'
                                      : '待定');
                              return SizedBox(
                                width: 112,
                                child: PosterGridCard(
                                  item: item,
                                  subtitle: sub,
                                  onTap: () => _openSubject(item),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                      if (_rankBoards.isNotEmpty) ...[
                        SectionHeader(
                          title: '电影口碑榜单',
                          moreLabel: '更多榜单',
                          onMore: widget.onSwitchToRankTab,
                        ),
                        SizedBox(
                          height: 184,
                          child: ListView.separated(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            scrollDirection: Axis.horizontal,
                            itemCount: _rankBoards.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 12),
                            itemBuilder: (_, idx) {
                              final b = _rankBoards[idx];
                              return RankBoardPreviewCard(
                                board: b,
                                fallbackColor: _boardPalette[idx % _boardPalette.length],
                                onTap: () => _openCollection(
                                  b.id,
                                  b.title,
                                  showRank: true,
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                      if (_chartBoards.isNotEmpty) ...[
                        SectionHeader(
                          title: '豆瓣电影片单',
                          moreLabel: '查看全部',
                          onMore: widget.onSwitchToRankTab,
                        ),
                        SizedBox(
                          height: 132,
                          child: ListView.separated(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            scrollDirection: Axis.horizontal,
                            itemCount: _chartBoards.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 12),
                            itemBuilder: (_, idx) {
                              final b = _chartBoards[idx];
                              return RankBoardPreviewCard(
                                board: b,
                                width: 210,
                                height: 128,
                                fallbackColor:
                                    _boardPalette[(idx + 2) % _boardPalette.length],
                                onTap: () => _openCollection(
                                  b.id,
                                  b.title,
                                  showRank: true,
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Center(
                        child: Text(
                          '数据来源：豆瓣电影',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark
                                ? DoubanColors.darkTextMuted
                                : DoubanColors.lightTextMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }
}

const _boardPalette = [
  Color(0xFF3A4F41),
  Color(0xFF4A4E69),
  Color(0xFF6B4F4F),
  Color(0xFF2B4162),
  Color(0xFF4B5D67),
];

class _PosterGrid3 extends StatelessWidget {
  const _PosterGrid3({required this.items, required this.onTap});

  final List<SubjectItem> items;
  final ValueChanged<SubjectItem> onTap;

  @override
  Widget build(BuildContext context) {
    final visible = items.take(6).toList();
    return GridView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 14,
        crossAxisSpacing: 10,
        childAspectRatio: 0.54,
      ),
      itemCount: visible.length,
      itemBuilder: (_, i) => PosterGridCard(
        item: visible[i],
        onTap: () => onTap(visible[i]),
      ),
    );
  }
}

class _QuickEntriesRow extends StatelessWidget {
  const _QuickEntriesRow({
    required this.onFind,
    required this.onWeekly,
    required this.onSoon,
    required this.onTop250,
  });

  final VoidCallback onFind;
  final VoidCallback onWeekly;
  final VoidCallback onSoon;
  final VoidCallback onTop250;

  @override
  Widget build(BuildContext context) {
    final items = [
      (Icons.travel_explore_rounded, '找电影', Color(0xFF26A65B), onFind),
      (Icons.local_fire_department_rounded, '口碑榜', Color(0xFFE67E22), onWeekly),
      (Icons.upcoming_rounded, '即将上映', Color(0xFF3498DB), onSoon),
      (Icons.workspace_premium_rounded, 'Top250', Color(0xFFD4AC0D), onTop250),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: items.map((e) {
          return PressScale(
            style: AppPress.pill,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: e.$4,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: e.$3.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(e.$1, color: e.$3, size: 22),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      e.$2,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

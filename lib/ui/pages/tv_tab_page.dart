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

class TvTabPage extends ConsumerStatefulWidget {
  const TvTabPage({super.key});

  @override
  ConsumerState<TvTabPage> createState() => _TvTabPageState();
}

class _TvTabPageState extends ConsumerState<TvTabPage> {
  static const _tvCategories = [
    ('tv_hot', '热门'),
    ('tv_domestic', '国产剧'),
    ('tv_american', '美剧'),
    ('tv_japanese', '日剧'),
    ('tv_korean', '韩剧'),
    ('tv_animation', '动画'),
  ];

  bool _loading = true;
  bool _switchingCat = false;
  String? _error;

  String _activeCatId = 'tv_hot';
  String _activeCatLabel = '热门';
  List<SubjectItem> _tvHot = const [];
  int _tvHotTotal = 0;

  List<SubjectItem> _variety = const [];
  int _varietyTotal = 0;

  List<RankBoard> _rankBoards = const [];
  List<RankBoard> _chartBoards = const [];

  @override
  void initState() {
    super.initState();
    final cached = ref.read(pageCacheProvider).loadTvHomeSync(_activeCatId);
    if (cached != null) {
      _tvHot = cached.tvHot;
      _tvHotTotal = cached.tvHotTotal;
      _variety = cached.variety;
      _varietyTotal = cached.varietyTotal;
      _rankBoards = cached.rankBoards;
      _chartBoards = cached.chartBoards;
      _loading = false;
    }
    _loadData();
  }

  bool get _hasAnyData =>
      _tvHot.isNotEmpty || _variety.isNotEmpty || _rankBoards.isNotEmpty;

  Future<void> _loadData() async {
    final api = ref.read(doubanApiProvider);
    final cache = ref.read(pageCacheProvider);
    final interests = ref.read(userInterestsProvider.notifier);
    final catId = _activeCatId;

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
      api.fetchCollection(catId, count: 6).then((res) {
        if (!mounted || _activeCatId != catId) return;
        interests.recordFromSubjects(res.items);
        setState(() {
          _tvHot = res.items;
          _tvHotTotal = res.total;
          _loading = false;
          _error = null;
        });
      }).catchError((_) {
        failed++;
      }),
      api.fetchCollection('tv_variety_show', count: 6).then((res) {
        if (!mounted) return;
        interests.recordFromSubjects(res.items);
        setState(() {
          _variety = res.items;
          _varietyTotal = res.total;
          _loading = false;
          _error = null;
        });
      }).catchError((_) {
        failed++;
      }),
      api.fetchTvModules().then((modules) {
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
        cache.saveTvHome(
          catId,
          TvHomeSnapshot(
            tvHot: _tvHot,
            tvHotTotal: _tvHotTotal,
            variety: _variety,
            varietyTotal: _varietyTotal,
            rankBoards: _rankBoards,
            chartBoards: _chartBoards,
          ),
        ),
      );
      if (_loading) setState(() => _loading = false);
    } else if (failed >= tasks.length) {
      setState(() {
        _error = '加载电视首页失败，请检查网络连接';
        _loading = false;
      });
    }
  }

  Future<void> _switchCategory(String id, String label) async {
    if (id == _activeCatId) return;
    final cached = ref.read(pageCacheProvider).loadTvHomeSync(id);
    setState(() {
      _activeCatId = id;
      _activeCatLabel = label;
      if (cached != null && cached.tvHot.isNotEmpty) {
        _tvHot = cached.tvHot;
        _tvHotTotal = cached.tvHotTotal;
      }
      _switchingCat = true;
    });
    try {
      final res = await ref.read(doubanApiProvider).fetchCollection(id, count: 6);
      if (!mounted || _activeCatId != id) return;
      ref.read(userInterestsProvider.notifier).recordFromSubjects(res.items);
      setState(() {
        _tvHot = res.items;
        _tvHotTotal = res.total;
      });
      unawaited(
        ref.read(pageCacheProvider).saveTvHome(
              id,
              TvHomeSnapshot(
                tvHot: _tvHot,
                tvHotTotal: _tvHotTotal,
                variety: _variety,
                varietyTotal: _varietyTotal,
                rankBoards: _rankBoards,
                chartBoards: _chartBoards,
              ),
            ),
      );
    } catch (_) {
      if (mounted && _activeCatId == id) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('切换「$label」失败，请检查网络后重试')),
        );
      }
    } finally {
      if (mounted && _activeCatId == id) {
        setState(() => _switchingCat = false);
      }
    }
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
          subjectType: 'tv',
          initialItem: item,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: SearchEntryBar(
          onTap: () => Navigator.of(context).push(
            ParallaxPageRoute(builder: (_) => const SearchPage()),
          ),
          hintText: '搜索电视剧 / 综艺 / 动画',
        ),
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
                      SectionHeader(
                        title: '热播新剧',
                        moreLabel: _tvHotTotal > 0 ? '全部 $_tvHotTotal' : '全部',
                        onMore: () => _openCollection(
                          _activeCatId,
                          '热播新剧 · $_activeCatLabel',
                        ),
                      ),
                      SizedBox(
                        height: 36,
                        child: ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          scrollDirection: Axis.horizontal,
                          itemCount: _tvCategories.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, idx) {
                            final cat = _tvCategories[idx];
                            final selected = cat.$1 == _activeCatId;
                            return PressScale(
                              style: AppPress.pill,
                              child: ChoiceChip(
                                label: Text(
                                  cat.$2,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                  ),
                                ),
                                selected: selected,
                                visualDensity: VisualDensity.compact,
                                selectedColor:
                                    DoubanColors.green.withValues(alpha: 0.16),
                                side: BorderSide.none,
                                showCheckmark: false,
                                onSelected: (_) => _switchCategory(cat.$1, cat.$2),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 12),
                      AnimatedOpacity(
                        duration: const Duration(milliseconds: 180),
                        opacity: _switchingCat ? 0.5 : 1.0,
                        child: GridView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 14,
                            crossAxisSpacing: 10,
                            childAspectRatio: 0.54,
                          ),
                          itemCount: _tvHot.take(6).length,
                          itemBuilder: (_, i) => PosterGridCard(
                            item: _tvHot[i],
                            onTap: () => _openSubject(_tvHot[i]),
                          ),
                        ),
                      ),
                      if (_variety.isNotEmpty) ...[
                        SectionHeader(
                          title: '热播综艺',
                          moreLabel:
                              _varietyTotal > 0 ? '全部 $_varietyTotal' : '全部',
                          onMore: () =>
                              _openCollection('tv_variety_show', '热播综艺'),
                        ),
                        GridView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 14,
                            crossAxisSpacing: 10,
                            childAspectRatio: 0.54,
                          ),
                          itemCount: _variety.take(6).length,
                          itemBuilder: (_, i) => PosterGridCard(
                            item: _variety[i],
                            onTap: () => _openSubject(_variety[i]),
                          ),
                        ),
                      ],
                      if (_rankBoards.isNotEmpty) ...[
                        const SectionHeader(title: '剧集与综艺口碑榜'),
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
                                fallbackColor:
                                    _tvPalette[idx % _tvPalette.length],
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
                        const SectionHeader(title: '豆瓣电视片单'),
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
                                    _tvPalette[(idx + 2) % _tvPalette.length],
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
                    ],
                  ),
                ),
    );
  }
}

const _tvPalette = [
  Color(0xFF2B4162),
  Color(0xFF5D4E6D),
  Color(0xFF3E5C5B),
  Color(0xFF774936),
  Color(0xFF455A64),
];

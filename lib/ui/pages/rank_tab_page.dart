import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/page_transitions.dart';
import '../../core/theme.dart';
import '../../models/douban_models.dart';
import '../../providers/app_providers.dart';
import '../../services/page_cache_service.dart';
import '../../widgets/douban_widgets.dart';
import 'collection_detail_page.dart';

class RankTabPage extends ConsumerStatefulWidget {
  const RankTabPage({super.key});

  @override
  ConsumerState<RankTabPage> createState() => _RankTabPageState();
}

class _RankTabPageState extends ConsumerState<RankTabPage> {
  bool _loading = true;
  String? _error;

  List<RankBoard> _movieRanks = const [];
  List<RankBoard> _movieCharts = const [];
  List<RankBoard> _tvRanks = const [];
  List<RankBoard> _tvCharts = const [];

  @override
  void initState() {
    super.initState();
    final cached = ref.read(pageCacheProvider).loadRankHomeSync();
    if (cached != null) {
      _movieRanks = cached.movieRanks;
      _movieCharts = cached.movieCharts;
      _tvRanks = cached.tvRanks;
      _tvCharts = cached.tvCharts;
      _loading = false;
    }
    _loadData();
  }

  bool get _hasAnyData => _movieRanks.isNotEmpty || _tvRanks.isNotEmpty;

  Future<void> _loadData() async {
    final api = ref.read(doubanApiProvider);
    final cache = ref.read(pageCacheProvider);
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
      api.fetchMovieModules().then((mv) {
        if (!mounted) return;
        setState(() {
          _movieRanks = mv.rankBoards;
          _movieCharts = mv.chartBoards;
          _loading = false;
          _error = null;
        });
      }).catchError((_) {
        failed++;
      }),
      api.fetchTvModules().then((tv) {
        if (!mounted) return;
        setState(() {
          _tvRanks = tv.rankBoards;
          _tvCharts = tv.chartBoards;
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
        cache.saveRankHome(
          RankHomeSnapshot(
            movieRanks: _movieRanks,
            movieCharts: _movieCharts,
            tvRanks: _tvRanks,
            tvCharts: _tvCharts,
          ),
        ),
      );
      if (_loading) setState(() => _loading = false);
    } else if (failed >= tasks.length) {
      setState(() {
        _error = '加载口碑榜单失败，请重试';
        _loading = false;
      });
    }
  }

  void _openBoard(RankBoard board) {
    Navigator.of(context).push(
      ParallaxPageRoute(
        builder: (_) => CollectionDetailPage(
          collectionId: board.id,
          title: board.title,
          showRank: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '口碑榜单',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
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
                      if (_movieRanks.isNotEmpty) ...[
                        const SectionHeader(title: '电影权威榜单'),
                        ..._movieRanks.asMap().entries.map(
                              (e) => Padding(
                                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                                child: RankBoardPreviewCard(
                                  board: e.value,
                                  width: double.infinity,
                                  height: 168,
                                  fallbackColor:
                                      _palette[e.key % _palette.length],
                                  onTap: () => _openBoard(e.value),
                                ),
                              ),
                            ),
                      ],
                      if (_tvRanks.isNotEmpty) ...[
                        const SectionHeader(title: '剧集与综艺口碑榜'),
                        ..._tvRanks.asMap().entries.map(
                              (e) => Padding(
                                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                                child: RankBoardPreviewCard(
                                  board: e.value,
                                  width: double.infinity,
                                  height: 168,
                                  fallbackColor:
                                      _palette[(e.key + 2) % _palette.length],
                                  onTap: () => _openBoard(e.value),
                                ),
                              ),
                            ),
                      ],
                      if (_movieCharts.isNotEmpty) ...[
                        const SectionHeader(title: '年度与主题电影片单'),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              mainAxisSpacing: 12,
                              crossAxisSpacing: 12,
                              childAspectRatio: 1.48,
                            ),
                            itemCount: _movieCharts.length,
                            itemBuilder: (_, i) => RankBoardPreviewCard(
                              board: _movieCharts[i],
                              width: double.infinity,
                              height: double.infinity,
                              fallbackColor:
                                  _palette[(i + 1) % _palette.length],
                              onTap: () => _openBoard(_movieCharts[i]),
                            ),
                          ),
                        ),
                      ],
                      if (_tvCharts.isNotEmpty) ...[
                        const SectionHeader(title: '年度与主题剧集片单'),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              mainAxisSpacing: 12,
                              crossAxisSpacing: 12,
                              childAspectRatio: 1.48,
                            ),
                            itemCount: _tvCharts.length,
                            itemBuilder: (_, i) => RankBoardPreviewCard(
                              board: _tvCharts[i],
                              width: double.infinity,
                              height: double.infinity,
                              fallbackColor:
                                  _palette[(i + 3) % _palette.length],
                              onTap: () => _openBoard(_tvCharts[i]),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
    );
  }
}

const _palette = [
  Color(0xFF3A4F41),
  Color(0xFF4A4E69),
  Color(0xFF6B4F4F),
  Color(0xFF2B4162),
  Color(0xFF4B5D67),
];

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
import '../../widgets/subject_quick_actions.dart';
import 'subject_detail_page.dart';

class CollectionDetailPage extends ConsumerStatefulWidget {
  const CollectionDetailPage({
    super.key,
    required this.collectionId,
    required this.title,
    this.showRank = false,
  });

  final String collectionId;
  final String title;
  final bool showRank;

  @override
  ConsumerState<CollectionDetailPage> createState() =>
      _CollectionDetailPageState();
}

class _CollectionDetailPageState extends ConsumerState<CollectionDetailPage> {
  final _scrollCtrl = ScrollController();
  final List<SubjectItem> _items = [];
  int _total = 0;
  int _loadReqId = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    final cached = ref.read(pageCacheProvider).getCollection(widget.collectionId);
    if (cached != null && cached.items.isNotEmpty) {
      _items.addAll(cached.items);
      _total = cached.total;
      _hasMore = _items.length < _total;
      _loading = false;
      _load(reset: true, silent: true);
    } else {
      _load(reset: true);
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loadingMore || _loading || !_hasMore) return;
    if (_items.length >= _total) return;
    if (_scrollCtrl.position.pixels >=
        _scrollCtrl.position.maxScrollExtent - 320) {
      _load(reset: false);
    }
  }

  Future<void> _load({
    required bool reset,
    bool silent = false,
    bool forceRefresh = false,
  }) async {
    final reqId = reset ? ++_loadReqId : _loadReqId;
    if (reset) {
      if (!silent) {
        setState(() {
          _loading = _items.isEmpty;
          _loadingMore = false;
          _hasMore = true;
          _error = null;
        });
      }
    } else {
      setState(() => _loadingMore = true);
    }
    try {
      final res = await ref.read(doubanApiProvider).fetchCollection(
            widget.collectionId,
            start: reset ? 0 : _items.length,
            count: 20,
            forceRefresh: forceRefresh,
          );
      if (!mounted || reqId != _loadReqId) return;
      ref.read(userInterestsProvider.notifier).recordFromSubjects(res.items);
      setState(() {
        if (reset) _items.clear();
        _items.addAll(res.items);
        _total = res.total;
        _hasMore = res.items.isNotEmpty && _items.length < res.total;
        _loading = false;
        _loadingMore = false;
        _error = null;
      });
      if (_items.isNotEmpty) {
        ref.read(pageCacheProvider).putCollection(
              widget.collectionId,
              CollectionCacheEntry(
                items: List<SubjectItem>.unmodifiable(_items.take(40)),
                total: _total,
                savedAt: DateTime.now(),
              ),
            );
      }
    } catch (_) {
      if (!mounted || reqId != _loadReqId) return;
      setState(() {
        if (_items.isEmpty) {
          _error = '加载列表失败，请重试';
        }
        _loading = false;
        _loadingMore = false;
      });
    }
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
    final gridMode = ref.watch(
      settingsProvider.select((s) => s.collectionGridMode),
    );
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            if (_total > 0)
              Text(
                '共 $_total 部',
                style: TextStyle(
                  fontSize: 11.5,
                  color: isDark
                      ? DoubanColors.darkTextMuted
                      : DoubanColors.lightTextMuted,
                ),
              ),
          ],
        ),
        actions: [
          PressScale(
            style: AppPress.icon,
            child: IconButton(
              tooltip: gridMode ? '切换列表视图' : '切换海报视图',
              onPressed: () => ref
                  .read(settingsProvider.notifier)
                  .setCollectionGridMode(!gridMode),
              icon: Icon(
                gridMode ? Icons.view_list_rounded : Icons.grid_view_rounded,
              ),
            ),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _items.isEmpty
              ? ErrorRetryView(message: _error!, onRetry: () => _load(reset: true))
              : RefreshIndicator(
                  color: DoubanColors.green,
                  onRefresh: () async {
                    final user = ref.read(authProvider);
                    if (user != null) {
                      ref
                          .read(userInterestsProvider.notifier)
                          .ensureSynced(user.uid);
                    }
                    await _load(reset: true, forceRefresh: true);
                  },
                  child: gridMode
                      ? GridView.builder(
                          controller: _scrollCtrl,
                          padding: const EdgeInsets.all(16),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 14,
                            crossAxisSpacing: 10,
                            childAspectRatio: 0.54,
                          ),
                          itemCount: _items.length + (_loadingMore ? 3 : 0),
                          itemBuilder: (_, i) {
                            if (i >= _items.length) {
                              return const Center(
                                child: CircularProgressIndicator(strokeWidth: 2),
                              );
                            }
                            return PosterGridCard(
                              item: _items[i],
                              rank: widget.showRank ? i + 1 : null,
                              onTap: () => _openSubject(_items[i]),
                            );
                          },
                        )
                      : ListView.separated(
                          controller: _scrollCtrl,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          itemCount: _items.length + (_loadingMore ? 1 : 0),
                          separatorBuilder: (_, __) => Divider(
                            height: 1,
                            indent: 16,
                            endIndent: 16,
                            color: isDark
                                ? DoubanColors.darkDivider
                                : DoubanColors.lightDivider,
                          ),
                          itemBuilder: (_, i) {
                            if (i >= _items.length) {
                              return const Padding(
                                padding: EdgeInsets.all(16),
                                child: Center(
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                ),
                              );
                            }
                            final item = _items[i];
                            final rank = i + 1;
                            return PressScale(
                              style: AppPress.row,
                              child: InkWell(
                                onTap: () => _openSubject(item),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (widget.showRank)
                                        Container(
                                          width: 40,
                                          padding: const EdgeInsets.only(top: 2),
                                          child: Text(
                                            'No.$rank',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: rank == 1
                                                  ? DoubanColors.rankGold
                                                  : rank == 2
                                                      ? DoubanColors.rankSilver
                                                      : rank == 3
                                                          ? DoubanColors
                                                              .rankBronze
                                                          : Colors.grey,
                                            ),
                                          ),
                                        ),
                                      SubjectPosterWithBadge(
                                        item: item,
                                        width: 74,
                                        height: 106,
                                        borderRadius: 6,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.title,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            if (item.rating > 0)
                                              Row(
                                                children: [
                                                  DoubanStarRow(
                                                    rating10: item.rating,
                                                    size: 13,
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Text(
                                                    item.rating
                                                        .toStringAsFixed(1),
                                                    style: const TextStyle(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: DoubanColors
                                                          .starGold,
                                                    ),
                                                  ),
                                                ],
                                              )
                                            else
                                              Text(
                                                item.nullRatingReason.isNotEmpty
                                                    ? item.nullRatingReason
                                                    : '暂无评分',
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  color: Colors.grey.shade500,
                                                ),
                                              ),
                                            const SizedBox(height: 6),
                                            if (item.cardSubtitle.isNotEmpty)
                                              Text(
                                                item.cardSubtitle,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  color: isDark
                                                      ? DoubanColors
                                                          .darkTextSecondary
                                                      : DoubanColors
                                                          .lightTextSecondary,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Padding(
                                        padding: const EdgeInsets.only(top: 14),
                                        child: QuickInterestActions(
                                          item: item,
                                          compact: widget.showRank,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
    );
  }
}

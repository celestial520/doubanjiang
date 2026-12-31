import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/page_transitions.dart';
import '../../core/theme.dart';
import '../../core/ui_motion.dart';
import '../../models/douban_models.dart';
import '../../providers/app_providers.dart';
import '../../providers/user_interests_provider.dart';
import '../../widgets/douban_widgets.dart';
import '../../widgets/subject_quick_actions.dart';
import 'subject_detail_page.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  static const _hotKeywords = [
    '肖申克的救赎',
    '漫长的季节',
    '星际穿越',
    '狂飙',
    '奥本海默',
    '霸王别姬',
    '权力的游戏',
    '庆余年',
  ];

  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  final _scrollCtrl = ScrollController();

  String _filterType = 'all'; // 'all' | 'movie' | 'tv'
  String _lastQuery = '';
  bool _searching = false;
  bool _loadingMore = false;
  String? _error;
  int _rawOffset = 0;
  int _searchSeq = 0;
  bool _hasMore = true;
  final List<SubjectItem> _results = [];
  final Set<String> _seenIds = {};

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loadingMore || _searching || _lastQuery.isEmpty || !_hasMore) return;
    if (_scrollCtrl.position.pixels >=
        _scrollCtrl.position.maxScrollExtent - 280) {
      _runSearch(_lastQuery, reset: false);
    }
  }

  Future<void> _runSearch(String raw, {bool reset = true}) async {
    final q = raw.trim();
    if (q.isEmpty) return;
    final seq = reset ? ++_searchSeq : _searchSeq;
    const pageSize = 20;
    if (reset) {
      _focus.unfocus();
      _ctrl.text = q;
      _ctrl.selection = TextSelection.collapsed(offset: q.length);
      ref.read(searchHistoryProvider.notifier).add(q);
      setState(() {
        _lastQuery = q;
        _searching = true;
        _loadingMore = false;
        _error = null;
        _results.clear();
        _seenIds.clear();
        _rawOffset = 0;
        _hasMore = true;
      });
    } else {
      setState(() => _loadingMore = true);
    }
    final requestStart = reset ? 0 : _rawOffset;
    try {
      final (items, total) = await ref.read(doubanApiProvider).searchSubjects(
            q,
            start: requestStart,
            count: pageSize,
          );
      if (!mounted || seq != _searchSeq || _lastQuery != q) return;
      ref.read(userInterestsProvider.notifier).recordFromSubjects(items);
      setState(() {
        for (final item in items) {
          if (_seenIds.add(item.id)) {
            _results.add(item);
          }
        }
        _rawOffset = requestStart + pageSize;
        _hasMore = items.isNotEmpty && _rawOffset < total;
        _searching = false;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _error = '搜索失败，请稍后重试';
        _searching = false;
        _loadingMore = false;
      });
    }
  }

  List<SubjectItem> get _filteredResults {
    if (_filterType == 'all') return _results;
    return _results.where((e) => e.effectiveType == _filterType).toList();
  }

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(searchHistoryProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filtered = _filteredResults;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: 12),
          child: Container(
            height: 38,
            decoration: BoxDecoration(
              color: isDark ? DoubanColors.darkCard : DoubanColors.lightSubtle,
              borderRadius: BorderRadius.circular(19),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Icon(Icons.search_rounded, size: 19, color: Colors.grey.shade500),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    focusNode: _focus,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (v) => _runSearch(v),
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      hintText: '搜索电影 / 电视剧 / 综艺',
                      border: InputBorder.none,
                      isDense: true,
                    ),
                    style: const TextStyle(fontSize: 14.5),
                  ),
                ),
                if (_ctrl.text.isNotEmpty)
                  GestureDetector(
                    onTap: () {
                      _ctrl.clear();
                      setState(() {
                        _lastQuery = '';
                        _results.clear();
                        _error = null;
                      });
                      _focus.requestFocus();
                    },
                    child: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: Colors.grey.shade500,
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => _runSearch(_ctrl.text),
            child: const Text(
              '搜索',
              style: TextStyle(
                color: DoubanColors.green,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
      body: _lastQuery.isEmpty
          ? ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (history.isNotEmpty) ...[
                  Row(
                    children: [
                      const Text(
                        '搜索历史',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.delete_outline_rounded, size: 19),
                        onPressed: () =>
                            ref.read(searchHistoryProvider.notifier).clear(),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: history
                        .map(
                          (h) => PressScale(
                            style: AppPress.pill,
                            child: ActionChip(
                              label: Text(h, style: const TextStyle(fontSize: 13)),
                              onPressed: () => _runSearch(h),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 22),
                ],
                const Text(
                  '大家都在搜',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _hotKeywords
                      .map(
                        (k) => PressScale(
                          style: AppPress.pill,
                          child: ActionChip(
                            label: Text(k, style: const TextStyle(fontSize: 13)),
                            onPressed: () => _runSearch(k),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Row(
                    children: [
                      for (final opt in const [
                        ('all', '全部'),
                        ('movie', '电影'),
                        ('tv', '剧集/综艺'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(opt.$2),
                            selected: _filterType == opt.$1,
                            visualDensity: VisualDensity.compact,
                            showCheckmark: false,
                            side: BorderSide.none,
                            selectedColor:
                                DoubanColors.green.withValues(alpha: 0.16),
                            onSelected: (_) =>
                                setState(() => _filterType = opt.$1),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: _searching
                      ? const Center(child: CircularProgressIndicator())
                      : _error != null && _results.isEmpty
                          ? ErrorRetryView(
                              message: _error!,
                              onRetry: () => _runSearch(_lastQuery),
                            )
                          : filtered.isEmpty
                              ? Center(
                                  child: Text(
                                    '没有找到相关影片',
                                    style: TextStyle(color: Colors.grey.shade500),
                                  ),
                                )
                              : ListView.separated(
                                  controller: _scrollCtrl,
                                  itemCount:
                                      filtered.length + (_loadingMore ? 1 : 0),
                                  separatorBuilder: (_, __) => Divider(
                                    height: 1,
                                    indent: 16,
                                    endIndent: 16,
                                    color: isDark
                                        ? DoubanColors.darkDivider
                                        : DoubanColors.lightDivider,
                                  ),
                                  itemBuilder: (_, i) {
                                    if (i >= filtered.length) {
                                      return const Padding(
                                        padding: EdgeInsets.all(16),
                                        child: Center(
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        ),
                                      );
                                    }
                                    final item = filtered[i];
                                    return PressScale(
                                      style: AppPress.row,
                                      child: InkWell(
                                        onTap: () => Navigator.of(context).push(
                                          ParallaxPageRoute(
                                            builder: (_) => SubjectDetailPage(
                                              subjectId: item.id,
                                              subjectType: item.effectiveType,
                                              initialItem: item,
                                            ),
                                          ),
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 12,
                                          ),
                                          child: Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              SubjectPosterWithBadge(
                                                item: item,
                                                width: 68,
                                                height: 98,
                                                borderRadius: 6,
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Row(
                                                      children: [
                                                        Container(
                                                          padding:
                                                              const EdgeInsets
                                                                  .symmetric(
                                                            horizontal: 5,
                                                            vertical: 1,
                                                          ),
                                                          decoration:
                                                              BoxDecoration(
                                                            color: DoubanColors
                                                                .green
                                                                .withValues(
                                                                    alpha: 0.14),
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(4),
                                                          ),
                                                          child: Text(
                                                            item.effectiveIsTv
                                                                ? '剧集'
                                                                : '电影',
                                                            style:
                                                                const TextStyle(
                                                              fontSize: 10.5,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                              color: DoubanColors
                                                                  .green,
                                                            ),
                                                          ),
                                                        ),
                                                        const SizedBox(width: 6),
                                                        Expanded(
                                                          child: Text(
                                                            item.title,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style:
                                                                const TextStyle(
                                                              fontSize: 15.5,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                    const SizedBox(height: 6),
                                                    if (item.rating > 0)
                                                      Row(
                                                        children: [
                                                          DoubanStarRow(
                                                            rating10:
                                                                item.rating,
                                                            size: 12.5,
                                                          ),
                                                          const SizedBox(
                                                              width: 5),
                                                          Text(
                                                            item.rating
                                                                .toStringAsFixed(
                                                                    1),
                                                            style:
                                                                const TextStyle(
                                                              fontSize: 12.5,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                              color: DoubanColors
                                                                  .starGold,
                                                            ),
                                                          ),
                                                        ],
                                                      )
                                                    else
                                                      Text(
                                                        '暂无评分',
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          color: Colors
                                                              .grey.shade500,
                                                        ),
                                                      ),
                                                    const SizedBox(height: 6),
                                                    if (item.cardSubtitle
                                                        .isNotEmpty)
                                                      Text(
                                                        item.cardSubtitle,
                                                        maxLines: 2,
                                                        overflow: TextOverflow
                                                            .ellipsis,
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
                                              const SizedBox(width: 10),
                                              Padding(
                                                padding: const EdgeInsets.only(top: 12),
                                                child: QuickInterestActions(
                                                  item: item,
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
              ],
            ),
    );
  }
}

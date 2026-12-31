import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/page_transitions.dart';
import '../../core/theme.dart';
import '../../core/ui_motion.dart';
import '../../models/douban_models.dart';
import '../../providers/app_providers.dart';
import '../../providers/user_interests_provider.dart';
import '../../widgets/douban_widgets.dart';
import '../../widgets/subject_quick_actions.dart';
import 'subject_detail_page.dart';

/// Official-style celebrity/actor detail page showing bio and full filmography
/// with sort toggle (by rating / by release time), watched badges, and quick
/// wish/done actions.
class CelebrityDetailPage extends ConsumerStatefulWidget {
  const CelebrityDetailPage({
    super.key,
    required this.credit,
  });

  final CreditItem credit;

  @override
  ConsumerState<CelebrityDetailPage> createState() =>
      _CelebrityDetailPageState();
}

class _CelebrityDetailPageState extends ConsumerState<CelebrityDetailPage> {
  final _scrollCtrl = ScrollController();

  CelebrityDetail? _detail;
  final List<CelebrityWork> _works = [];
  int _total = 0;
  int _worksReqId = 0;
  String _sortBy = 'vote'; // 'vote' | 'time'
  bool _loadingWorks = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _expandIntro = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _loadProfile();
    _loadWorks(reset: true);
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loadingWorks || _loadingMore || !_hasMore) return;
    if (_works.length >= _total) return;
    if (_scrollCtrl.position.pixels >=
        _scrollCtrl.position.maxScrollExtent - 320) {
      _loadWorks(reset: false);
    }
  }

  Future<void> _loadProfile() async {
    if (widget.credit.id.isEmpty) return;
    try {
      final detail = await ref
          .read(doubanApiProvider)
          .fetchCelebrityDetail(widget.credit.id);
      if (mounted) setState(() => _detail = detail);
    } catch (_) {
      // 保留从上页传入的头像与姓名作为降级展示
    }
  }

  Future<void> _loadWorks({required bool reset}) async {
    final reqId = reset ? ++_worksReqId : _worksReqId;
    final reqSort = _sortBy;
    if (reset) {
      setState(() {
        _loadingWorks = true;
        _loadingMore = false;
        _hasMore = true;
        _error = null;
      });
    } else {
      setState(() => _loadingMore = true);
    }
    try {
      final (list, total) =
          await ref.read(doubanApiProvider).fetchCelebrityWorks(
                widget.credit.id,
                start: reset ? 0 : _works.length,
                count: 20,
                sortBy: reqSort,
                fallbackName: widget.credit.name,
              );
      if (!mounted || reqId != _worksReqId || reqSort != _sortBy) return;
      ref
          .read(userInterestsProvider.notifier)
          .recordFromSubjects(list.map((w) => w.subject));
      setState(() {
        if (reset) _works.clear();
        _works.addAll(list);
        _total = total;
        _hasMore = list.isNotEmpty && _works.length < total;
        _loadingWorks = false;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || reqId != _worksReqId) return;
      setState(() {
        _error = '加载作品列表失败，请重试';
        _loadingWorks = false;
        _loadingMore = false;
      });
    }
  }

  void _switchSort(String sort) {
    if (sort == _sortBy) return;
    setState(() => _sortBy = sort);
    _loadWorks(reset: true);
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
    final name =
        (_detail?.name.isNotEmpty ?? false) ? _detail!.name : widget.credit.name;
    final avatar = (_detail?.avatarUrl.isNotEmpty ?? false)
        ? _detail!.avatarUrl
        : widget.credit.avatarUrl;
    final meta = _detail?.metaSummary ?? '';
    final intro = _detail?.intro.trim() ?? '';

    return Scaffold(
      appBar: AppBar(
        title: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        actions: [
          if (widget.credit.id.isNotEmpty)
            IconButton(
              tooltip: '在浏览器打开',
              icon: const Icon(Icons.open_in_new_rounded, size: 20),
              onPressed: () => launchUrl(
                Uri.parse(
                  'https://movie.douban.com/celebrity/${widget.credit.id}/',
                ),
                mode: LaunchMode.externalApplication,
              ),
            ),
        ],
      ),
      body: RefreshIndicator(
        color: DoubanColors.green,
        onRefresh: () async {
          await Future.wait([_loadProfile(), _loadWorks(reset: true)]);
        },
        child: CustomScrollView(
          controller: _scrollCtrl,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        DoubanImage(
                          url: avatar,
                          width: 86,
                          height: 118,
                          borderRadius: 10,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              if ((_detail?.latinName.isNotEmpty ?? false) &&
                                  _detail!.latinName != name) ...[
                                const SizedBox(height: 3),
                                Text(
                                  _detail!.latinName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: isDark
                                        ? DoubanColors.darkTextSecondary
                                        : DoubanColors.lightTextSecondary,
                                  ),
                                ),
                              ],
                              if (meta.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  meta,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    height: 1.4,
                                    color: isDark
                                        ? DoubanColors.darkTextSecondary
                                        : DoubanColors.lightTextSecondary,
                                  ),
                                ),
                              ] else if (widget.credit.role.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  widget.credit.role,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: isDark
                                        ? DoubanColors.darkTextSecondary
                                        : DoubanColors.lightTextSecondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (intro.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      GestureDetector(
                        onTap: () =>
                            setState(() => _expandIntro = !_expandIntro),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              intro,
                              maxLines: _expandIntro ? null : 3,
                              overflow: _expandIntro
                                  ? TextOverflow.visible
                                  : TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.5,
                                color: isDark
                                    ? DoubanColors.darkTextSecondary
                                    : DoubanColors.lightTextSecondary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _expandIntro ? '收起简介' : '展开简介',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: DoubanColors.green,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Row(
                  children: [
                    Text(
                      _total > 0 ? '影视作品 · $_total' : '影视作品',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    for (final opt in const [
                      ('vote', '按评分'),
                      ('time', '按时间'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: ChoiceChip(
                          label: Text(
                            opt.$2,
                            style: const TextStyle(fontSize: 12),
                          ),
                          selected: _sortBy == opt.$1,
                          showCheckmark: false,
                          visualDensity: VisualDensity.compact,
                          side: BorderSide.none,
                          selectedColor:
                              DoubanColors.green.withValues(alpha: 0.16),
                          onSelected: (_) => _switchSort(opt.$1),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (_loadingWorks)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null && _works.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: ErrorRetryView(
                  message: _error!,
                  onRetry: () => _loadWorks(reset: true),
                ),
              )
            else if (_works.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Text(
                    '暂无收录的影视作品',
                    style: TextStyle(color: Colors.grey.shade500),
                  ),
                ),
              )
            else
              SliverList.separated(
                itemCount: _works.length + (_loadingMore ? 1 : 0),
                separatorBuilder: (_, __) => Divider(
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: isDark
                      ? DoubanColors.darkDivider
                      : DoubanColors.lightDivider,
                ),
                itemBuilder: (_, i) {
                  if (i >= _works.length) {
                    return const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    );
                  }
                  final work = _works[i];
                  final item = work.subject;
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
                          crossAxisAlignment: CrossAxisAlignment.start,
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
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          item.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      if (item.year.isNotEmpty) ...[
                                        const SizedBox(width: 6),
                                        Text(
                                          item.year,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: Colors.grey.shade500,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 5),
                                  if (item.rating > 0)
                                    Row(
                                      children: [
                                        DoubanStarRow(
                                          rating10: item.rating,
                                          size: 12.5,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          item.rating.toStringAsFixed(1),
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: DoubanColors.starGold,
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
                                        fontSize: 12,
                                        color: Colors.grey.shade500,
                                      ),
                                    ),
                                  if (work.rolesLabel.isNotEmpty) ...[
                                    const SizedBox(height: 5),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: DoubanColors.green
                                            .withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        work.rolesLabel,
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          color: DoubanColors.green,
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (item.cardSubtitle.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      item.cardSubtitle,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: isDark
                                            ? DoubanColors.darkTextSecondary
                                            : DoubanColors.lightTextSecondary,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: QuickInterestActions(item: item),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }
}

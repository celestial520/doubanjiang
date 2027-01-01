import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/page_transitions.dart';
import '../../core/theme.dart';
import '../../core/ui_motion.dart';
import '../../models/douban_models.dart';
import '../../providers/app_providers.dart';
import '../../providers/user_interests_provider.dart';
import '../../services/page_cache_service.dart';
import '../../widgets/douban_widgets.dart';
import '../../widgets/subject_quick_actions.dart';
import 'login_webview_page.dart';
import 'review_detail_page.dart';
import 'celebrity_detail_page.dart';
import 'trailer_player_page.dart';

class SubjectDetailPage extends ConsumerStatefulWidget {
  const SubjectDetailPage({
    super.key,
    required this.subjectId,
    required this.subjectType,
    this.initialItem,
  });

  final String subjectId;
  final String subjectType; // 'movie' | 'tv'
  final SubjectItem? initialItem;

  @override
  ConsumerState<SubjectDetailPage> createState() => _SubjectDetailPageState();
}

class _SubjectDetailPageState extends ConsumerState<SubjectDetailPage> {
  SubjectItem? _item;
  RatingDetail? _rating;
  List<CreditItem> _credits = const [];
  List<PhotoItem> _photos = const [];
  List<TrailerItem> _trailers = const [];
  List<ShortComment> _comments = const [];
  int _commentsTotal = 0;
  String _commentOrder = 'hot';
  bool _commentsLoading = false;
  int _commentOrderReqId = 0;
  final Set<String> _votingCommentIds = {};
  List<ReviewItem> _reviews = const [];
  int _reviewsTotal = 0;
  List<SubjectItem> _recommendations = const [];

  bool _loading = true;
  bool _expandIntro = false;
  bool _wishBusy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final cached = ref.read(pageCacheProvider).getSubjectDetail(widget.subjectId);
    if (cached != null) {
      _item = cached.item;
      _rating = cached.rating;
      _credits = cached.credits;
      _photos = cached.photos;
      _trailers = cached.trailers;
      _comments = cached.comments;
      _commentsTotal = cached.commentsTotal;
      _reviews = cached.reviews;
      _reviewsTotal = cached.reviewsTotal;
      _recommendations = cached.recommendations;
      _loading = false;
    } else {
      _item = widget.initialItem;
    }
    _loadAll(silent: cached != null);
  }

  Future<void> _loadAll({bool silent = false}) async {
    final api = ref.read(doubanApiProvider);
    final cache = ref.read(pageCacheProvider);
    final interestsNotifier = ref.read(userInterestsProvider.notifier);

    if (!silent) {
      setState(() {
        _loading = _item == null;
        _error = null;
      });
    }

    final initialType = widget.subjectType == 'tv' ? 'tv' : 'movie';

    Future<void> loadSecondary(String type) {
      return Future.wait([
        api.fetchSubjectRating(type, widget.subjectId).then((v) {
          if (mounted) setState(() => _rating = v);
        }).catchError((_) {}),
        api.fetchSubjectCredits(type, widget.subjectId).then((v) {
          if (mounted) setState(() => _credits = v);
        }).catchError((_) {}),
        api.fetchSubjectPhotos(type, widget.subjectId, count: 10).then((v) {
          if (mounted) setState(() => _photos = v);
        }).catchError((_) {}),
        api.fetchSubjectTrailers(type, widget.subjectId).then((v) {
          if (mounted) setState(() => _trailers = v);
        }).catchError((_) {}),
        api
            .fetchSubjectInterests(
              type,
              widget.subjectId,
              count: 6,
              orderBy: _commentOrder,
            )
            .then((v) {
          if (mounted) {
            setState(() {
              _comments = v.$1;
              _commentsTotal = v.$2;
            });
          }
        }).catchError((_) {}),
        api.fetchSubjectReviews(type, widget.subjectId, count: 4).then((v) {
          if (mounted) {
            setState(() {
              _reviews = v.$1;
              _reviewsTotal = v.$2;
            });
          }
        }).catchError((_) {}),
        api.fetchRecommendations(type, widget.subjectId, count: 10).then((v) {
          interestsNotifier.recordFromSubjects(v);
          if (mounted) setState(() => _recommendations = v);
        }).catchError((_) {}),
      ]);
    }

    try {
      // Launch detail AND all secondary sections concurrently on frame 1 so the
      // page renders in 1 RTT instead of a 2-stage waterfall.
      final detailFuture =
          api.fetchSubjectDetail(initialType, widget.subjectId);
      final secondaryFuture = loadSecondary(initialType);

      final detail = await detailFuture;
      if (detail.id.isEmpty) {
        throw StateError('影片详情返回为空');
      }
      final resolvedType = detail.effectiveType;
      interestsNotifier.recordFromSubjects([detail]);
      if (mounted) {
        setState(() {
          _item = detail;
          _loading = false;
        });
      }

      if (resolvedType != initialType) {
        await loadSecondary(resolvedType);
      } else {
        await secondaryFuture;
      }

      if (!mounted || _item == null) return;
      cache.putSubjectDetail(
        widget.subjectId,
        SubjectDetailCacheEntry(
          item: _item!,
          savedAt: DateTime.now(),
          rating: _rating,
          credits: _credits,
          photos: _photos,
          trailers: _trailers,
          comments: _comments,
          commentsTotal: _commentsTotal,
          reviews: _reviews,
          reviewsTotal: _reviewsTotal,
          recommendations: _recommendations,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      if (_item == null) {
        setState(() {
          _error = '加载影片详情失败，请重试';
          _loading = false;
        });
      }
    }
  }

  Future<void> _switchCommentOrder(String order) async {
    if (order == _commentOrder || _item == null) return;
    final prevOrder = _commentOrder;
    final reqId = ++_commentOrderReqId;
    setState(() {
      _commentOrder = order;
      _commentsLoading = true;
    });
    try {
      final (list, total) = await ref.read(doubanApiProvider).fetchSubjectInterests(
            _item!.effectiveType,
            _item!.id,
            count: 6,
            orderBy: order,
          );
      if (!mounted || reqId != _commentOrderReqId) return;
      setState(() {
        _comments = list;
        _commentsTotal = total;
        _commentsLoading = false;
      });
    } catch (_) {
      if (!mounted || reqId != _commentOrderReqId) return;
      setState(() {
        _commentOrder = prevOrder;
        _commentsLoading = false;
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('切换短评排序失败，请重试'),
            duration: Duration(milliseconds: 1600),
          ),
        );
    }
  }

  Future<void> _voteComment(ShortComment comment) async {
    if (comment.id.isEmpty || _votingCommentIds.contains(comment.id)) return;
    if (!await _ensureLoggedIn()) return;
    final item = _item;
    if (item == null || !mounted) return;
    setState(() => _votingCommentIds.add(comment.id));
    try {
      final result = await ref.read(doubanApiProvider).voteShortComment(
            subjectId: item.id,
            commentId: comment.id,
            currentVoteCount: comment.voteCount,
            currentlyVoted: comment.isVoted,
            subjectType: item.effectiveType,
          );
      ref.read(pageCacheProvider).invalidateSubjectDetail(item.id);
      if (!mounted) return;
      setState(() {
        _comments = _comments
            .map(
              (c) => c.id == comment.id
                  ? c.copyWith(
                      voteCount: result.voteCount,
                      isVoted: result.isVoted,
                    )
                  : c,
            )
            .toList();
      });
    } catch (e) {
      if (!mounted) return;
      final msg = e is StateError ? e.message : '点赞失败，请重试';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(msg),
            duration: const Duration(milliseconds: 1600),
          ),
        );
    } finally {
      if (mounted) setState(() => _votingCommentIds.remove(comment.id));
    }
  }

  Future<bool> _ensureLoggedIn() async {
    if (ref.read(authProvider) != null) return true;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('需要登录豆瓣账号'),
        content: const Text('登录后即可标记「想看 / 在看 / 看过」、打星评分并发表短评。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: DoubanColors.green),
            child: const Text('去登录'),
          ),
        ],
      ),
    );
    if (go == true && mounted) {
      await Navigator.of(context).push(
        ParallaxPageRoute(builder: (_) => const LoginWebViewPage()),
      );
      return ref.read(authProvider) != null;
    }
    return false;
  }

  Future<void> _toggleWishDirectly() async {
    if (_wishBusy) return;
    if (!await _ensureLoggedIn()) return;
    final item = _item;
    if (item == null || !mounted) return;
    setState(() => _wishBusy = true);
    try {
      final interestsNotifier = ref.read(userInterestsProvider.notifier);
      interestsNotifier.recordFromSubjects([item]);
      final nowWish = await interestsNotifier.quickToggleWish(item.id);
      ref.read(pageCacheProvider).invalidateSubjectDetail(item.id);
      if (mounted) {
        setState(() {
          _item = nowWish
              ? item.copyWith(userInterest: const UserInterest(status: 'wish'))
              : item.copyWith(clearInterest: true);
        });
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(nowWish ? '已加入想看' : '已取消想看'),
              duration: const Duration(milliseconds: 1400),
            ),
          );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('操作失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _wishBusy = false);
    }
  }

  Future<void> _openRatingSheet(String targetStatus) async {
    if (!await _ensureLoggedIn()) return;
    if (!mounted) return;

    final item = _item;
    if (item == null) return;
    final interestsNotifier = ref.read(userInterestsProvider.notifier);
    final currentInterest = resolveEffectiveInterest(
      item,
      ref.read(userInterestsProvider),
      isLoggedIn: ref.read(authProvider) != null || !interestsNotifier.signedOut,
      removedIds: interestsNotifier.removedIds,
    );
    final updated = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      sheetAnimationStyle: DoubanTheme.sheetAnimation,
      builder: (_) => RatingDialogSheet(
        subjectTitle: item.title,
        initialStatus: targetStatus,
        initialInterest: currentInterest,
        onSubmit: ({
          required status,
          required rating,
          required comment,
          required tags,
        }) async {
          await interestsNotifier.submitInterest(
            subjectId: item.id,
            status: status,
            rating: rating,
            comment: comment,
            tags: tags,
          );
          ref.read(pageCacheProvider).invalidateSubjectDetail(item.id);
          if (mounted) {
            setState(() {
              _item = item.copyWith(
                userInterest: UserInterest(
                  status: status,
                  rating: rating,
                  comment: comment,
                  tags: tags
                      .split(RegExp(r'\s+'))
                      .where((e) => e.isNotEmpty)
                      .toList(),
                ),
              );
            });
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('已同步到你的豆瓣账号')),
            );
          }
        },
        onRemove: () async {
          await interestsNotifier.removeInterest(item.id);
          ref.read(pageCacheProvider).invalidateSubjectDetail(item.id);
          if (mounted) {
            setState(() => _item = item.copyWith(clearInterest: true));
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('已删除标记')),
            );
          }
        },
      ),
    );
    if (updated == true) _loadAll(silent: true);
  }

  void _openAllComments() {
    if (_item == null) return;
    Navigator.of(context).push(
      ParallaxPageRoute(
        builder: (_) => _AllCommentsPage(
          subjectId: _item!.id,
          subjectType: _item!.effectiveType,
          title: _item!.title,
        ),
      ),
    );
  }

  void _openImageViewer(List<String> urls, int initialIndex) {
    if (urls.isEmpty) return;
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.black,
        pageBuilder: (_, __, ___) => _FullscreenImageViewer(
          urls: urls,
          initialIndex: initialIndex,
        ),
        transitionsBuilder: (_, anim, __, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final headerColor = parseHexColor(item?.headerBgColor) ?? const Color(0xFF2D353C);
    final darker = Color.lerp(headerColor, Colors.black, 0.42) ?? headerColor;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (_loading && item == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if ((_error != null || item == null) && item == null) {
      return Scaffold(
        appBar: AppBar(),
        body: ErrorRetryView(
          message: _error ?? '加载影片详情失败，请重试',
          onRetry: _loadAll,
        ),
      );
    }
    final interestsMap = ref.watch(userInterestsProvider);
    final isLoggedIn = ref.watch(authProvider) != null || !ref.read(userInterestsProvider.notifier).signedOut;
    final removedIds = ref.read(userInterestsProvider.notifier).removedIds;
    final effectiveInterest = resolveEffectiveInterest(
      item,
      interestsMap,
      isLoggedIn: isLoggedIn,
      removedIds: removedIds,
    );
    final s = effectiveInterest != null
        ? item.copyWith(userInterest: effectiveInterest)
        : item.copyWith(clearInterest: true);

    return Scaffold(
      backgroundColor: isDark ? DoubanColors.darkBg : DoubanColors.lightBg,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: darker,
            foregroundColor: Colors.white,
            title: Text(
              s.effectiveIsTv ? '电视' : '电影',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            actions: [
              IconButton(
                tooltip: '在浏览器打开',
                icon: const Icon(Icons.open_in_new_rounded, size: 20),
                onPressed: () => launchUrl(
                  Uri.parse('https://movie.douban.com/subject/${s.id}/'),
                  mode: LaunchMode.externalApplication,
                ),
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [darker, headerColor, isDark ? DoubanColors.darkBg : DoubanColors.lightBg],
                  stops: const [0.0, 0.82, 1.0],
                ),
              ),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      GestureDetector(
                        onTap: () => _openImageViewer([s.largeCoverUrl], 0),
                        child: DoubanImage(
                          url: s.coverUrl,
                          width: 108,
                          height: 154,
                          borderRadius: 10,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.title,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                height: 1.2,
                              ),
                            ),
                            if (s.originalTitle.isNotEmpty &&
                                s.originalTitle != s.title) ...[
                              const SizedBox(height: 4),
                              Text(
                                '${s.originalTitle}${s.year.isNotEmpty ? ' (${s.year})' : ''}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                            const SizedBox(height: 8),
                            if (s.honorInfos.isNotEmpty)
                              Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFD166).withValues(alpha: 0.22),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(0xFFFFD166).withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Text(
                                  '${s.honorInfos.first.title}${s.honorInfos.first.rank > 0 ? ' No.${s.honorInfos.first.rank}' : ''}',
                                  style: const TextStyle(
                                    color: Color(0xFFFFE59E),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            Text(
                              s.metaSummary,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12.5,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _ActionButton(
                          label: s.userInterest?.status == 'wish' ? '已想看' : '想看',
                          icon: s.userInterest?.status == 'wish'
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          active: s.userInterest?.status == 'wish',
                          loading: _wishBusy,
                          onTap: _toggleWishDirectly,
                          onLongPress: () => _openRatingSheet('wish'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ActionButton(
                          label: s.userInterest?.status == 'doing' ? '在看中' : '在看',
                          icon: s.userInterest?.status == 'doing'
                              ? Icons.visibility_rounded
                              : Icons.visibility_outlined,
                          active: s.userInterest?.status == 'doing',
                          onTap: () => _openRatingSheet('doing'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ActionButton(
                          label: s.userInterest?.status == 'done'
                              ? (s.userInterest!.rating > 0
                                  ? '看过 ${s.userInterest!.rating}★'
                                  : '已看过')
                              : '看过',
                          icon: s.userInterest?.status == 'done'
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                          active: s.userInterest?.status == 'done',
                          onTap: () => _openRatingSheet('done'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _DoubanRatingCard(subject: s, detail: _rating),
                ],
              ),
            ),
          ),
          if (s.intro.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '剧情简介',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    GestureDetector(
                      onTap: () => setState(() => _expandIntro = !_expandIntro),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            s.intro.trim(),
                            maxLines: _expandIntro ? null : 4,
                            overflow: _expandIntro
                                ? TextOverflow.visible
                                : TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              height: 1.55,
                              color: isDark
                                  ? DoubanColors.darkText
                                  : DoubanColors.lightText,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _expandIntro ? '收起' : '展开',
                            style: const TextStyle(
                              fontSize: 13,
                              color: DoubanColors.green,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_credits.isNotEmpty)
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionHeader(title: '演职员'),
                  SizedBox(
                    height: 148,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      scrollDirection: Axis.horizontal,
                      itemCount: _credits.take(16).length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (_, idx) {
                        final c = _credits[idx];
                        return PressScale(
                          style: AppPress.card,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => Navigator.of(context).push(
                              ParallaxPageRoute(
                                builder: (_) => CelebrityDetailPage(credit: c),
                              ),
                            ),
                            child: SizedBox(
                              width: 78,
                              child: Column(
                                children: [
                                  DoubanImage(
                                    url: c.avatarUrl,
                                    width: 78,
                                    height: 102,
                                    borderRadius: 8,
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    c.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    c.role,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: Colors.grey.shade500,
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
            ),
          if (_trailers.isNotEmpty || _photos.isNotEmpty)
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionHeader(title: '预告片与剧照'),
                  SizedBox(
                    height: 120,
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      scrollDirection: Axis.horizontal,
                      children: [
                        ..._trailers.take(4).toList().asMap().entries.map(
                              (entry) {
                                final idx = entry.key;
                                final tr = entry.value;
                                return Padding(
                                  padding: const EdgeInsets.only(right: 10),
                                  child: PressScale(
                                    style: AppPress.card,
                                    child: GestureDetector(
                                      onTap: () {
                                        if (tr.videoUrl.isNotEmpty) {
                                          Navigator.of(context).push(
                                            ParallaxPageRoute(
                                              builder: (_) => TrailerPlayerPage(
                                                trailers: _trailers,
                                                initialIndex: idx,
                                                subjectTitle: s.title,
                                              ),
                                            ),
                                          );
                                        }
                                      },
                                      child: Stack(
                                        alignment: Alignment.center,
                                        children: [
                                          DoubanImage(
                                            url: tr.coverUrl,
                                            width: 190,
                                            height: 118,
                                            borderRadius: 8,
                                          ),
                                          Container(
                                            width: 42,
                                            height: 42,
                                            decoration: BoxDecoration(
                                              color: Colors.black54,
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: Colors.white70,
                                                width: 1.5,
                                              ),
                                            ),
                                            child: const Icon(
                                              Icons.play_arrow_rounded,
                                              color: Colors.white,
                                              size: 26,
                                            ),
                                          ),
                                          Positioned(
                                            left: 6,
                                            top: 6,
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 5,
                                                vertical: 1.5,
                                              ),
                                              decoration: BoxDecoration(
                                                color: Colors.black54,
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                              child: const Text(
                                                '预告片',
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ),
                                          if (tr.runtime.isNotEmpty)
                                            Positioned(
                                              right: 6,
                                              bottom: 6,
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 5,
                                                  vertical: 1.5,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: Colors.black54,
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  tr.runtime,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                        ..._photos.asMap().entries.map(
                              (e) => Padding(
                                padding: const EdgeInsets.only(right: 10),
                                child: PressScale(
                                  style: AppPress.card,
                                  child: GestureDetector(
                                    onTap: () => _openImageViewer(
                                      _photos.map((p) => p.largeUrl).toList(),
                                      e.key,
                                    ),
                                    child: DoubanImage(
                                      url: e.value.normalUrl,
                                      width: 170,
                                      height: 118,
                                      borderRadius: 8,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          if (_comments.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isDark ? DoubanColors.darkCard : DoubanColors.lightCard,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '短评 · $_commentsTotal',
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          _OrderToggle(
                            value: _commentOrder,
                            onChanged: _switchCommentOrder,
                          ),
                        ],
                      ),
                      if (_commentsLoading) ...[
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: const LinearProgressIndicator(
                            minHeight: 2.5,
                            color: DoubanColors.green,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      AnimatedOpacity(
                        opacity: _commentsLoading ? 0.5 : 1.0,
                        duration: const Duration(milliseconds: 160),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final e in _comments.asMap().entries) ...[
                              if (e.key > 0) const Divider(height: 20),
                              _CommentTile(
                                comment: e.value,
                                voting: _votingCommentIds.contains(e.value.id),
                                onVote: () => _voteComment(e.value),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Center(
                        child: TextButton(
                          onPressed: _openAllComments,
                          child: const Text(
                            '查看全部短评',
                            style: TextStyle(
                              color: DoubanColors.green,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_reviews.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isDark ? DoubanColors.darkCard : DoubanColors.lightCard,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '影评 · $_reviewsTotal',
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ..._reviews.asMap().entries.map((e) {
                        final r = e.value;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (e.key > 0) const Divider(height: 20),
                            PressScale(
                              style: AppPress.row,
                              child: InkWell(
                                onTap: () => Navigator.of(context).push(
                                  ParallaxPageRoute(
                                    builder: (_) =>
                                        ReviewDetailPage(review: r),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      r.title,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        Text(
                                          r.userName,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: Colors.grey.shade500,
                                          ),
                                        ),
                                        if (r.ratingValue > 0) ...[
                                          const SizedBox(width: 8),
                                          DoubanStarRow(
                                            rating10: r.ratingValue * 2.0,
                                            size: 11.5,
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      r.abstractText,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        height: 1.45,
                                        color: isDark
                                            ? DoubanColors.darkTextSecondary
                                            : DoubanColors.lightTextSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${formatCount(r.usefulCount)} 有用',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: Colors.grey.shade500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                      }),
                    ],
                  ),
                ),
              ),
            ),
          if (_recommendations.isNotEmpty)
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionHeader(title: '喜欢这部作品的人也喜欢'),
                  SizedBox(
                    height: 214,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      scrollDirection: Axis.horizontal,
                      itemCount: _recommendations.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (_, idx) {
                        final rec = _recommendations[idx];
                        return SizedBox(
                          width: 112,
                          child: PosterGridCard(
                            item: rec,
                            onTap: () => Navigator.of(context).push(
                              ParallaxPageRoute(
                                builder: (_) => SubjectDetailPage(
                                  subjectId: rec.id,
                                  subjectType: rec.effectiveType,
                                  initialItem: rec,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 36)),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
    this.onLongPress,
    this.loading = false,
  });

  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return PressScale(
      style: AppPress.pill,
      child: Material(
        color: active ? DoubanColors.starGold : Colors.white.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: loading ? null : onTap,
          onLongPress: loading ? null : onLongPress,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (loading)
                  SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: active ? Colors.white : DoubanColors.starGold,
                    ),
                  )
                else
                  Icon(
                    icon,
                    size: 17,
                    color: active ? Colors.white : DoubanColors.starGold,
                  ),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: active ? Colors.white : DoubanColors.lightText,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DoubanRatingCard extends StatelessWidget {
  const _DoubanRatingCard({required this.subject, this.detail});

  final SubjectItem subject;
  final RatingDetail? detail;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                '豆瓣评分™',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (detail != null && detail!.typeRanks.isNotEmpty)
                Text(
                  detail!.typeRanks.first.label,
                  style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (subject.rating > 0)
            Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      subject.rating.toStringAsFixed(1),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        height: 1.0,
                      ),
                    ),
                    const SizedBox(height: 4),
                    DoubanStarRow(
                      rating10: subject.rating,
                      size: 13,
                      emptyColor: Colors.white24,
                    ),
                  ],
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    children: List.generate(5, (idx) {
                      final starCount = 5 - idx;
                      final ratio = detail != null && detail!.stats.length == 5
                          ? detail!.stats[starCount - 1]
                          : 0.0;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 44,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: List.generate(
                                  starCount,
                                  (_) => const Icon(
                                    Icons.star_rounded,
                                    size: 8.5,
                                    color: Colors.white60,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(3),
                                child: LinearProgressIndicator(
                                  value: ratio,
                                  minHeight: 6,
                                  backgroundColor: Colors.white12,
                                  valueColor: const AlwaysStoppedAnimation<Color>(
                                    DoubanColors.starGold,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ),
                ),
              ],
            )
          else
            Text(
              subject.nullRatingReason.isNotEmpty
                  ? subject.nullRatingReason
                  : '暂无评分',
              style: const TextStyle(color: Colors.white70, fontSize: 15),
            ),
          if (subject.ratingCount > 0 || (detail?.doneCount ?? 0) > 0) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                [
                  if (subject.ratingCount > 0)
                    '${formatCount(subject.ratingCount)}人评分',
                  if ((detail?.doneCount ?? 0) > 0)
                    '${formatCount(detail!.doneCount)}看过',
                  if ((detail?.wishCount ?? 0) > 0)
                    '${formatCount(detail!.wishCount)}想看',
                ].join(' · '),
                style: const TextStyle(color: Colors.white60, fontSize: 11),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _OrderToggle extends StatelessWidget {
  const _OrderToggle({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final opt in const [('hot', '热门'), ('latest', '最新')])
            Material(
              color: value == opt.$1
                  ? DoubanColors.green.withValues(alpha: isDark ? 0.24 : 0.14)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => onChanged(opt.$1),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5,
                  ),
                  child: Text(
                    opt.$2,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight:
                          value == opt.$1 ? FontWeight.w700 : FontWeight.w500,
                      color: value == opt.$1
                          ? DoubanColors.green
                          : Colors.grey.shade600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({
    required this.comment,
    this.onVote,
    this.voting = false,
  });

  final ShortComment comment;
  final VoidCallback? onVote;
  final bool voting;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final voted = comment.isVoted;
    final activeColor = voted ? DoubanColors.green : Colors.grey.shade500;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            DoubanAvatar(
              url: comment.userAvatar,
              radius: 13,
              fallbackName: comment.userName,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          comment.userName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (comment.ratingValue > 0) ...[
                        const SizedBox(width: 6),
                        DoubanStarRow(
                          rating10: comment.ratingValue * 2.0,
                          size: 11,
                        ),
                      ],
                    ],
                  ),
                  if (comment.createTime.isNotEmpty)
                    Text(
                      comment.createTime.split(' ').first,
                      style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500),
                    ),
                ],
              ),
            ),
            Material(
              color: voted
                  ? DoubanColors.green.withValues(alpha: isDark ? 0.22 : 0.12)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: voting ? null : onVote,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (voting)
                        SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: activeColor,
                          ),
                        )
                      else
                        Icon(
                          voted
                              ? Icons.thumb_up_rounded
                              : Icons.thumb_up_outlined,
                          size: 14,
                          color: activeColor,
                        ),
                      const SizedBox(width: 4),
                      Text(
                        formatCount(comment.voteCount),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: voted ? FontWeight.w700 : FontWeight.w400,
                          color: activeColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        Text(
          comment.comment,
          style: TextStyle(
            fontSize: 14,
            height: 1.5,
            color: isDark ? DoubanColors.darkText : DoubanColors.lightText,
          ),
        ),
      ],
    );
  }
}

class _AllCommentsPage extends ConsumerStatefulWidget {
  const _AllCommentsPage({
    required this.subjectId,
    required this.subjectType,
    required this.title,
  });

  final String subjectId;
  final String subjectType;
  final String title;

  @override
  ConsumerState<_AllCommentsPage> createState() => _AllCommentsPageState();
}

class _AllCommentsPageState extends ConsumerState<_AllCommentsPage> {
  final _scrollCtrl = ScrollController();
  final List<ShortComment> _items = [];
  String _order = 'hot';
  int _total = 0;
  int _reqId = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  final Set<String> _votingIds = {};

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _load(reset: true);
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loadingMore || _loading || !_hasMore || _items.length >= _total) return;
    if (_scrollCtrl.position.pixels >=
        _scrollCtrl.position.maxScrollExtent - 280) {
      _load(reset: false);
    }
  }

  Future<void> _load({required bool reset}) async {
    final reqId = reset ? ++_reqId : _reqId;
    final reqOrder = _order;
    setState(() {
      if (reset) {
        _loading = true;
        _loadingMore = false;
        _hasMore = true;
        _error = null;
      } else {
        _loadingMore = true;
      }
    });
    try {
      final (list, total) = await ref.read(doubanApiProvider).fetchSubjectInterests(
            widget.subjectType,
            widget.subjectId,
            start: reset ? 0 : _items.length,
            count: 20,
            orderBy: reqOrder,
          );
      if (!mounted || reqId != _reqId || reqOrder != _order) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(list);
        _total = total;
        _hasMore = list.isNotEmpty && _items.length < total;
        _loading = false;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || reqId != _reqId) return;
      setState(() {
        _error = '加载短评失败，请重试';
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  Future<void> _vote(ShortComment comment) async {
    if (comment.id.isEmpty || _votingIds.contains(comment.id)) return;
    if (ref.read(authProvider) == null) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('需要登录豆瓣账号'),
          content: const Text('登录后即可为喜欢的短评点赞。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(backgroundColor: DoubanColors.green),
              child: const Text('去登录'),
            ),
          ],
        ),
      );
      if (go == true && mounted) {
        await Navigator.of(context).push(
          ParallaxPageRoute(builder: (_) => const LoginWebViewPage()),
        );
      }
      if (!mounted || ref.read(authProvider) == null) return;
    }
    setState(() => _votingIds.add(comment.id));
    try {
      final result = await ref.read(doubanApiProvider).voteShortComment(
            subjectId: widget.subjectId,
            commentId: comment.id,
            currentVoteCount: comment.voteCount,
            currentlyVoted: comment.isVoted,
            subjectType: widget.subjectType,
          );
      ref.read(pageCacheProvider).invalidateSubjectDetail(widget.subjectId);
      if (!mounted) return;
      setState(() {
        for (var idx = 0; idx < _items.length; idx++) {
          if (_items[idx].id == comment.id) {
            _items[idx] = _items[idx].copyWith(
              voteCount: result.voteCount,
              isVoted: result.isVoted,
            );
            break;
          }
        }
      });
    } catch (e) {
      if (!mounted) return;
      final msg = e is StateError ? e.message : '点赞失败，请重试';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(msg),
            duration: const Duration(milliseconds: 1600),
          ),
        );
    } finally {
      if (mounted) setState(() => _votingIds.remove(comment.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${widget.title} · 全部短评',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: _OrderToggle(
              value: _order,
              onChanged: (v) {
                if (v == _order) return;
                setState(() => _order = v);
                _load(reset: true);
              },
            ),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _items.isEmpty
              ? ErrorRetryView(message: _error!, onRetry: () => _load(reset: true))
              : ListView.separated(
              controller: _scrollCtrl,
              padding: const EdgeInsets.all(16),
              itemCount: _items.length + (_loadingMore ? 1 : 0),
              separatorBuilder: (_, __) => const Divider(height: 24),
              itemBuilder: (_, i) {
                if (i >= _items.length) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(12),
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  );
                }
                return _CommentTile(
                  comment: _items[i],
                  voting: _votingIds.contains(_items[i].id),
                  onVote: () => _vote(_items[i]),
                );
              },
            ),
    );
  }
}

class _FullscreenImageViewer extends StatefulWidget {
  const _FullscreenImageViewer({
    required this.urls,
    required this.initialIndex,
  });

  final List<String> urls;
  final int initialIndex;

  @override
  State<_FullscreenImageViewer> createState() => _FullscreenImageViewerState();
}

class _FullscreenImageViewerState extends State<_FullscreenImageViewer> {
  late final PageController _ctrl;
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _ctrl = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        title: Text('${_index + 1} / ${widget.urls.length}'),
      ),
      body: PageView.builder(
        controller: _ctrl,
        itemCount: widget.urls.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (_, i) => InteractiveViewer(
          maxScale: 4.0,
          child: Center(
            child: DoubanImage(
              url: widget.urls[i],
              borderRadius: 0,
              fit: BoxFit.contain,
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/page_transitions.dart';
import '../core/theme.dart';
import '../core/ui_motion.dart';
import '../models/douban_models.dart';
import '../providers/app_providers.dart';
import '../providers/user_interests_provider.dart';
import '../ui/pages/login_webview_page.dart';
import 'douban_widgets.dart';

/// Resolves the freshest [UserInterest] for [item], preferring the global
/// reactive [interestsMap] over stale item snapshots.
UserInterest? resolveEffectiveInterest(
  SubjectItem item,
  Map<String, UserInterest> interestsMap, {
  bool isLoggedIn = true,
  Set<String> removedIds = const {},
}) {
  if (interestsMap.containsKey(item.id)) return interestsMap[item.id];
  if (removedIds.contains(item.id)) return null;
  if (!isLoggedIn && interestsMap.isEmpty) return null;
  return item.userInterest;
}

/// Compact translucent status badge rendered on poster cards (`已看` / `想看` / `在看`).
class SubjectStatusBadge extends StatelessWidget {
  const SubjectStatusBadge({super.key, required this.interest});

  final UserInterest interest;

  @override
  Widget build(BuildContext context) {
    final (String label, Color bg) = switch (interest.status) {
      'done' => (
          interest.rating > 0 ? '已看 ${interest.rating}★' : '已看',
          DoubanColors.green.withValues(alpha: 0.90),
        ),
      'wish' => ('想看', const Color(0xFFE67E22).withValues(alpha: 0.90)),
      'doing' => ('在看', const Color(0xFF2980B9).withValues(alpha: 0.90)),
      _ => ('', Colors.transparent),
    };
    if (label.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          height: 1.15,
        ),
      ),
    );
  }
}

/// Quick 「想看」 (one-tap toggle) + 「已看」 (opens rating sheet) pill buttons
/// for search results and collection/rank list rows, matching DoubanJiang's
/// Material 3 green tonal design.
class QuickInterestActions extends ConsumerStatefulWidget {
  const QuickInterestActions({
    super.key,
    required this.item,
    this.compact = false,
  });

  final SubjectItem item;
  final bool compact;

  @override
  ConsumerState<QuickInterestActions> createState() =>
      _QuickInterestActionsState();
}

class _QuickInterestActionsState extends ConsumerState<QuickInterestActions> {
  bool _wishBusy = false;

  Future<bool> _ensureLoggedIn() async {
    if (ref.read(authProvider) != null) return true;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('需要登录豆瓣账号'),
        content: const Text('登录后即可一键标记「想看 / 已看」并同步到你的豆瓣账号。'),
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

  Future<void> _onTapWish() async {
    if (_wishBusy) return;
    if (!await _ensureLoggedIn()) return;
    if (!mounted) return;
    setState(() => _wishBusy = true);
    try {
      final nowWish = await ref
          .read(userInterestsProvider.notifier)
          .quickToggleWish(widget.item.id);
      ref.read(pageCacheProvider).invalidateSubjectDetail(widget.item.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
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

  Future<void> _onTapDone(UserInterest? current) async {
    if (!await _ensureLoggedIn()) return;
    if (!mounted) return;
    final notifier = ref.read(userInterestsProvider.notifier);
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      sheetAnimationStyle: DoubanTheme.sheetAnimation,
      builder: (_) => RatingDialogSheet(
        subjectTitle: widget.item.title,
        initialStatus: 'done',
        initialInterest: current,
        onSubmit: ({
          required status,
          required rating,
          required comment,
          required tags,
        }) async {
          await notifier.submitInterest(
            subjectId: widget.item.id,
            status: status,
            rating: rating,
            comment: comment,
            tags: tags,
          );
          ref.read(pageCacheProvider).invalidateSubjectDetail(widget.item.id);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('已同步到你的豆瓣账号'),
                duration: Duration(milliseconds: 1400),
              ),
            );
          }
        },
        onRemove: () async {
          await notifier.removeInterest(widget.item.id);
          ref.read(pageCacheProvider).invalidateSubjectDetail(widget.item.id);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('已删除标记'),
                duration: Duration(milliseconds: 1400),
              ),
            );
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final interests = ref.watch(userInterestsProvider);
    final isLoggedIn = ref.watch(authProvider) != null || !ref.read(userInterestsProvider.notifier).signedOut;
    final removedIds = ref.read(userInterestsProvider.notifier).removedIds;
    final effective = resolveEffectiveInterest(
      widget.item,
      interests,
      isLoggedIn: isLoggedIn,
      removedIds: removedIds,
    );
    final isWish = effective?.status == 'wish';
    final isDone = effective?.status == 'done';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final wishBg = isWish
        ? DoubanColors.green
        : DoubanColors.green.withValues(alpha: isDark ? 0.22 : 0.14);
    final wishFg = isWish ? Colors.white : DoubanColors.green;

    final doneBg = isDone
        ? DoubanColors.starGold.withValues(alpha: isDark ? 0.26 : 0.18)
        : (isDark ? DoubanColors.darkSubtle : DoubanColors.lightSubtle);
    final doneFg = isDone
        ? (isDark ? const Color(0xFFFFCA64) : const Color(0xFFB77400))
        : (isDark
            ? DoubanColors.darkTextSecondary
            : DoubanColors.lightTextSecondary);

    final doneLabel = isDone
        ? (effective!.rating > 0 ? '已看 ${effective.rating}★' : '已看过')
        : '已看';

    final minWidth = widget.compact ? 64.0 : 72.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PressScale(
          style: AppPress.pill,
          child: Material(
            color: wishBg,
            borderRadius: BorderRadius.circular(15),
            child: InkWell(
              borderRadius: BorderRadius.circular(15),
              onTap: _onTapWish,
              child: Container(
                constraints: BoxConstraints(minWidth: minWidth, minHeight: 30),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                alignment: Alignment.center,
                child: _wishBusy
                    ? SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: wishFg,
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isWish ? Icons.check_rounded : Icons.add_rounded,
                            size: 14,
                            color: wishFg,
                          ),
                          const SizedBox(width: 2),
                          Text(
                            isWish ? '已想看' : '想看',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: wishFg,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 7),
        PressScale(
          style: AppPress.pill,
          child: Material(
            color: doneBg,
            borderRadius: BorderRadius.circular(15),
            child: InkWell(
              borderRadius: BorderRadius.circular(15),
              onTap: () => _onTapDone(effective),
              child: Container(
                constraints: BoxConstraints(minWidth: minWidth, minHeight: 30),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isDone
                          ? Icons.check_circle_rounded
                          : Icons.star_outline_rounded,
                      size: 13.5,
                      color: doneFg,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      doneLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: doneFg,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Poster thumbnail with reactive top-right 「已看 / 想看 / 在看」 corner badge,
/// used on list rows in SearchPage and CollectionDetailPage (e.g. Top 250).
class SubjectPosterWithBadge extends ConsumerWidget {
  const SubjectPosterWithBadge({
    super.key,
    required this.item,
    required this.width,
    required this.height,
    this.borderRadius = 6,
  });

  final SubjectItem item;
  final double width;
  final double height;
  final double borderRadius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final interests = ref.watch(userInterestsProvider);
    final isLoggedIn = ref.watch(authProvider) != null || !ref.read(userInterestsProvider.notifier).signedOut;
    final removedIds = ref.read(userInterestsProvider.notifier).removedIds;
    final effective = resolveEffectiveInterest(
      item,
      interests,
      isLoggedIn: isLoggedIn,
      removedIds: removedIds,
    );
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          DoubanImage(
            url: item.coverUrl,
            width: width,
            height: height,
            borderRadius: borderRadius,
          ),
          if (effective != null)
            Positioned(
              right: 4,
              top: 4,
              child: SubjectStatusBadge(interest: effective),
            ),
        ],
      ),
    );
  }
}

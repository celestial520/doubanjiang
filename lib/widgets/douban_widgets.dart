import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../core/ui_motion.dart';
import '../models/douban_models.dart';
import '../providers/app_providers.dart';
import '../providers/user_interests_provider.dart';
import '../services/douban_api.dart';
import 'subject_quick_actions.dart';

class DoubanImage extends StatelessWidget {
  const DoubanImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.decodeWidth,
    this.borderRadius = 8,
    this.fit = BoxFit.cover,
  });

  final String url;
  final double? width;
  final double? height;
  /// Logical width hint used for memory/disk resize when [width] is unconstrained
  /// (e.g. inside Expanded/Stack), preventing full-resolution bitmap decodes.
  final double? decodeWidth;
  final double borderRadius;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final placeholder = Container(
      width: width,
      height: height,
      color: isDark ? DoubanColors.darkSubtle : DoubanColors.lightSubtle,
      alignment: Alignment.center,
      child: Icon(
        Icons.movie_outlined,
        size: 22,
        color: isDark ? DoubanColors.darkTextMuted : DoubanColors.lightTextMuted,
      ),
    );

    if (url.trim().isEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: placeholder,
      );
    }

    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final effectiveLogicalW = (width != null && width!.isFinite && width! > 0)
        ? width
        : ((decodeWidth != null && decodeWidth!.isFinite && decodeWidth! > 0)
            ? decodeWidth
            : null);
    final int? memW = effectiveLogicalW != null
        ? (effectiveLogicalW * dpr).round().clamp(64, 1080)
        : null;
    final int? memH = (memW == null && height != null && height!.isFinite && height! > 0)
        ? (height! * dpr).round().clamp(64, 1080)
        : null;

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: CachedNetworkImage(
        imageUrl: url,
        httpHeaders: DoubanApi.imageHeaders,
        width: width,
        height: height,
        memCacheWidth: memW,
        memCacheHeight: memH,
        maxWidthDiskCache: memW != null ? (memW * 1.25).round().clamp(160, 1080) : null,
        fit: fit,
        fadeInDuration: const Duration(milliseconds: 80),
        fadeOutDuration: Duration.zero,
        placeholder: (_, __) => placeholder,
        errorWidget: (_, __, ___) => placeholder,
      ),
    );
  }
}


/// Circular Douban user avatar backed by [CachedNetworkImage] with proper
/// Referer headers, URL normalization, and graceful fallback icon (never
/// leaving an empty grey circle on load failure).
class DoubanAvatar extends StatelessWidget {
  const DoubanAvatar({
    super.key,
    required this.url,
    this.radius = 24,
    this.fallbackName = '',
  });

  final String url;
  final double radius;
  final String fallbackName;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final diameter = radius * 2;
    final cleanUrl = DoubanApi.normalizeAvatarUrl(url);
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final memSize = (diameter * dpr).round().clamp(48, 320);

    final fallback = Container(
      width: diameter,
      height: diameter,
      decoration: BoxDecoration(
        color: DoubanColors.green.withValues(alpha: isDark ? 0.22 : 0.14),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: fallbackName.trim().isNotEmpty
          ? Text(
              fallbackName.trim().characters.first.toUpperCase(),
              style: TextStyle(
                color: DoubanColors.green,
                fontSize: radius * 0.85,
                fontWeight: FontWeight.w700,
              ),
            )
          : Icon(
              Icons.person_rounded,
              size: radius * 1.05,
              color: DoubanColors.green,
            ),
    );

    if (cleanUrl.isEmpty) return fallback;

    return ClipOval(
      child: SizedBox(
        width: diameter,
        height: diameter,
        child: CachedNetworkImage(
          imageUrl: cleanUrl,
          httpHeaders: DoubanApi.avatarHeaders,
          width: diameter,
          height: diameter,
          memCacheWidth: memSize,
          memCacheHeight: memSize,
          fit: BoxFit.cover,
          fadeInDuration: const Duration(milliseconds: 160),
          placeholder: (_, __) => fallback,
          errorWidget: (_, __, ___) => fallback,
        ),
      ),
    );
  }
}

class DoubanStarRow extends StatelessWidget {
  const DoubanStarRow({
    super.key,
    required this.rating10,
    this.size = 12,
    this.spacing = 0.5,
    this.emptyColor,
  });

  /// Rating on 0..10 scale (Douban standard).
  final double rating10;
  final double size;
  final double spacing;
  final Color? emptyColor;

  @override
  Widget build(BuildContext context) {
    final stars5 = (rating10 / 2.0).clamp(0.0, 5.0);
    final inactive = emptyColor ??
        (Theme.of(context).brightness == Brightness.dark
            ? Colors.white24
            : Colors.black12);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (i) {
        IconData icon;
        Color color;
        if (stars5 >= i + 0.75) {
          icon = Icons.star_rounded;
          color = DoubanColors.starGold;
        } else if (stars5 >= i + 0.25) {
          icon = Icons.star_half_rounded;
          color = DoubanColors.starGold;
        } else {
          icon = Icons.star_rounded;
          color = inactive;
        }
        return Padding(
          padding: EdgeInsets.only(right: i == 4 ? 0 : spacing),
          child: Icon(icon, size: size, color: color),
        );
      }),
    );
  }
}

class SearchEntryBar extends StatelessWidget {
  const SearchEntryBar({
    super.key,
    required this.onTap,
    this.hintText = '搜索电影 / 电视剧 / 综艺',
  });

  final VoidCallback onTap;
  final String hintText;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return PressScale(
      style: AppPress.action,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 38,
          decoration: BoxDecoration(
            color: isDark ? DoubanColors.darkCard : DoubanColors.lightSubtle,
            borderRadius: BorderRadius.circular(19),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Icon(
                Icons.search_rounded,
                size: 19,
                color: isDark
                    ? DoubanColors.darkTextMuted
                    : DoubanColors.lightTextMuted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  hintText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    color: isDark
                        ? DoubanColors.darkTextMuted
                        : DoubanColors.lightTextMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.moreLabel,
    this.onMore,
    this.trailing,
  });

  final String title;
  final String? moreLabel;
  final VoidCallback? onMore;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 12, 10),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: isDark ? DoubanColors.darkText : DoubanColors.lightText,
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 10),
            Expanded(child: trailing!),
          ] else
            const Spacer(),
          if (onMore != null)
            PressScale(
              style: AppPress.pill,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onMore,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        moreLabel ?? '全部',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: isDark
                              ? DoubanColors.darkTextSecondary
                              : DoubanColors.lightTextSecondary,
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 17,
                        color: isDark
                            ? DoubanColors.darkTextSecondary
                            : DoubanColors.lightTextSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class PosterGridCard extends ConsumerWidget {
  const PosterGridCard({
    super.key,
    required this.item,
    required this.onTap,
    this.rank,
    this.subtitle,
  });

  final SubjectItem item;
  final VoidCallback onTap;
  final int? rank;
  final String? subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final interests = ref.watch(userInterestsProvider);
    final isLoggedIn = ref.watch(authProvider) != null || !ref.read(userInterestsProvider.notifier).signedOut;
    final removedIds = ref.read(userInterestsProvider.notifier).removedIds;
    final effectiveInterest = resolveEffectiveInterest(
      item,
      interests,
      isLoggedIn: isLoggedIn,
      removedIds: removedIds,
    );
    return PressScale(
      style: AppPress.card,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DoubanImage(
                    url: item.thumbCoverUrl,
                    decodeWidth: 140,
                    borderRadius: 8,
                  ),
                  if (rank != null)
                    Positioned(
                      left: 5,
                      top: 5,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: rank == 1
                              ? DoubanColors.rankGold
                              : rank == 2
                                  ? DoubanColors.rankSilver
                                  : rank == 3
                                      ? DoubanColors.rankBronze
                                      : Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          'No.$rank',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  if (effectiveInterest != null)
                    Positioned(
                      right: 5,
                      top: 5,
                      child: SubjectStatusBadge(interest: effectiveInterest),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: isDark ? DoubanColors.darkText : DoubanColors.lightText,
              ),
            ),
            const SizedBox(height: 2),
            if (subtitle != null && subtitle!.isNotEmpty)
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: isDark
                      ? DoubanColors.darkTextMuted
                      : DoubanColors.lightTextMuted,
                ),
              )
            else if (item.rating > 0)
              Row(
                children: [
                  DoubanStarRow(rating10: item.rating, size: 11.5),
                  const SizedBox(width: 4),
                  Text(
                    item.rating.toStringAsFixed(1),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: isDark
                          ? DoubanColors.darkTextSecondary
                          : DoubanColors.lightTextSecondary,
                    ),
                  ),
                ],
              )
            else
              Text(
                item.nullRatingReason.isNotEmpty ? item.nullRatingReason : '暂无评分',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: isDark
                      ? DoubanColors.darkTextMuted
                      : DoubanColors.lightTextMuted,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class RankBoardPreviewCard extends StatelessWidget {
  const RankBoardPreviewCard({
    super.key,
    required this.board,
    required this.onTap,
    this.width = 248,
    this.height = 178,
    this.fallbackColor,
  });

  final RankBoard board;
  final VoidCallback onTap;
  final double width;
  final double height;
  final Color? fallbackColor;

  @override
  Widget build(BuildContext context) {
    final baseColor = parseHexColor(board.headerBgColor) ??
        fallbackColor ??
        const Color(0xFF3E4C59);
    final darker = Color.lerp(baseColor, Colors.black, 0.35) ?? baseColor;

    return PressScale(
      style: AppPress.card,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [baseColor, darker],
            ),
            boxShadow: [
              BoxShadow(
                color: baseColor.withValues(alpha: 0.22),
                blurRadius: 12,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              if (board.coverUrl.isNotEmpty)
                Positioned.fill(
                  child: Opacity(
                    opacity: 0.28,
                    child: DoubanImage(url: board.coverUrl, borderRadius: 0),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      board.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (board.previewItems.isNotEmpty)
                      ...board.previewItems.take(3).toList().asMap().entries.map(
                        (e) {
                          final idx = e.key + 1;
                          final s = e.value;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 7),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 18,
                                  child: Text(
                                    '$idx',
                                    style: TextStyle(
                                      color: idx == 1
                                          ? const Color(0xFFFFD166)
                                          : Colors.white70,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    s.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                if (s.rating > 0) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    s.rating.toStringAsFixed(1),
                                    style: const TextStyle(
                                      color: Color(0xFFFFAC2D),
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      )
                    else
                      Expanded(
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: Text(
                            board.subtitle.isNotEmpty
                                ? board.subtitle
                                : '查看完整片单',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    if (board.previewItems.isNotEmpty) const Spacer(),
                    Row(
                      children: [
                        Text(
                          board.itemsCount > 0
                              ? '共 ${board.itemsCount} 部 · 查看全部'
                              : '查看完整榜单',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11.5,
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          size: 15,
                          color: Colors.white70,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class RatingDialogSheet extends StatefulWidget {
  const RatingDialogSheet({
    super.key,
    required this.subjectTitle,
    required this.initialStatus,
    this.initialInterest,
    required this.onSubmit,
    this.onRemove,
  });

  final String subjectTitle;
  final String initialStatus; // 'wish' | 'doing' | 'done'
  final UserInterest? initialInterest;
  final Future<void> Function({
    required String status,
    required int rating,
    required String comment,
    required String tags,
  }) onSubmit;
  final Future<void> Function()? onRemove;

  @override
  State<RatingDialogSheet> createState() => _RatingDialogSheetState();
}

class _RatingDialogSheetState extends State<RatingDialogSheet> {
  static const _starLabels = ['', '很差', '较差', '还行', '推荐', '力荐'];

  late String _status;
  late int _rating;
  late final TextEditingController _commentCtrl;
  late final TextEditingController _tagsCtrl;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _status = widget.initialStatus;
    _rating = widget.initialInterest?.rating ?? 0;
    _commentCtrl = TextEditingController(text: widget.initialInterest?.comment ?? '');
    _tagsCtrl = TextEditingController(
      text: widget.initialInterest?.tags.join(' ') ?? '',
    );
  }

  @override
  void dispose() {
    _commentCtrl.dispose();
    _tagsCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await widget.onSubmit(
        status: _status,
        rating: _status == 'wish' ? 0 : _rating,
        comment: _commentCtrl.text,
        tags: _tagsCtrl.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('提交失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _handleRemove() async {
    if (_submitting || widget.onRemove == null) return;
    setState(() => _submitting = true);
    try {
      await widget.onRemove!();
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('删除标记失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, bottomInset + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.subjectTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              if (widget.onRemove != null && widget.initialInterest != null)
                TextButton(
                  onPressed: _submitting ? null : _handleRemove,
                  child: const Text(
                    '删除标记',
                    style: TextStyle(color: Colors.redAccent),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'wish', label: Text('想看')),
              ButtonSegment(value: 'doing', label: Text('在看')),
              ButtonSegment(value: 'done', label: Text('看过')),
            ],
            selected: {_status},
            onSelectionChanged: (s) => setState(() => _status = s.first),
          ),
          if (_status != 'wish') ...[
            const SizedBox(height: 18),
            Center(
              child: Text(
                _rating > 0 ? _starLabels[_rating] : '点击星星评分',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: _rating > 0 ? DoubanColors.starGold : Colors.grey,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(5, (idx) {
                final val = idx + 1;
                final active = val <= _rating;
                return PressScale(
                  style: AppPress.icon,
                  child: IconButton(
                    iconSize: 40,
                    onPressed: () => setState(() => _rating = val),
                    icon: Icon(
                      active ? Icons.star_rounded : Icons.star_outline_rounded,
                      color: active ? DoubanColors.starGold : Colors.grey.shade400,
                    ),
                  ),
                );
              }),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _tagsCtrl,
            decoration: const InputDecoration(
              labelText: '标签（空格分隔，可选）',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _commentCtrl,
            maxLines: 3,
            maxLength: 350,
            decoration: const InputDecoration(
              hintText: '写几句短评吧（可选）',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          PressScale(
            style: AppPress.action,
            child: FilledButton(
              onPressed: _submitting ? null : _handleSave,
              style: FilledButton.styleFrom(
                backgroundColor: DoubanColors.green,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: _submitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      '保存评分',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class ErrorRetryView extends StatelessWidget {
  const ErrorRetryView({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 42, color: Colors.grey.shade500),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
            ),
            const SizedBox(height: 14),
            PressScale(
              style: AppPress.pill,
              child: OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('重试'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

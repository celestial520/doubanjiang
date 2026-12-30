import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../models/douban_models.dart';
import '../../providers/app_providers.dart';
import '../../services/douban_api.dart';
import '../../widgets/douban_widgets.dart';

class ReviewDetailPage extends ConsumerStatefulWidget {
  const ReviewDetailPage({super.key, required this.review});

  final ReviewItem review;

  @override
  ConsumerState<ReviewDetailPage> createState() => _ReviewDetailPageState();
}

class _ReviewDetailPageState extends ConsumerState<ReviewDetailPage> {
  ReviewItem? _full;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res =
          await ref.read(doubanApiProvider).fetchReviewDetail(widget.review.id);
      if (!mounted) return;
      setState(() {
        _full = res;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  String _cleanHtml(String raw) {
    return raw
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n\n')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  @override
  Widget build(BuildContext context) {
    final r = _full ?? widget.review;
    final body = r.content.isNotEmpty ? _cleanHtml(r.content) : r.abstractText;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('影评详情', style: TextStyle(fontSize: 16)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Text(
            r.title,
            style: const TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: Colors.grey.shade300,
                backgroundImage: r.userAvatar.isNotEmpty
                    ? NetworkImage(r.userAvatar, headers: DoubanApi.imageHeaders)
                    : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          r.userName,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (r.ratingValue > 0) ...[
                          const SizedBox(width: 8),
                          DoubanStarRow(
                            rating10: r.ratingValue * 2.0,
                            size: 12.5,
                          ),
                        ],
                      ],
                    ),
                    if (r.createTime.isNotEmpty)
                      Text(
                        r.createTime,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Colors.grey.shade500,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 28),
          if (_loading && r.content.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            SelectableText(
              body,
              style: TextStyle(
                fontSize: 16,
                height: 1.75,
                color: isDark ? DoubanColors.darkText : DoubanColors.lightText,
              ),
            ),
          const SizedBox(height: 24),
          Text(
            '${formatCount(r.usefulCount)} 人觉得有用',
            style: TextStyle(fontSize: 12.5, color: Colors.grey.shade500),
          ),
        ],
      ),
    );
  }
}

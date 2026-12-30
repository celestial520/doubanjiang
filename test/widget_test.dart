import 'package:doubanjiang/core/page_transitions.dart';
import 'package:doubanjiang/core/ui_motion.dart';
import 'package:doubanjiang/models/douban_models.dart';
import 'package:doubanjiang/services/auth_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AuthStorage cookie parsing', () {
    test('extracts uid from dbcl2 cookie', () {
      const cookies = 'bid=abc123; dbcl2="12345678:xyztoken"; ck=AbCd';
      expect(AuthStorage.extractUidFromCookies(cookies), '12345678');
      expect(AuthStorage.extractCkFromCookies(cookies), 'AbCd');
    });

    test('returns empty string when missing', () {
      expect(AuthStorage.extractUidFromCookies('bid=abc'), '');
      expect(AuthStorage.extractCkFromCookies('bid=abc'), '');
    });
  });

  group('Douban models JSON parsing', () {
    test('parses SubjectItem from collection item', () {
      final item = SubjectItem.fromJson({
        'id': '1292052',
        'type': 'movie',
        'title': '肖申克的救赎',
        'rating': {'value': 9.7, 'count': 3000000},
        'cover': {'url': 'https://img3.doubanio.com/test.jpg'},
        'card_subtitle': '1994 / 美国 / 剧情 犯罪',
      });
      expect(item.id, '1292052');
      expect(item.title, '肖申克的救赎');
      expect(item.rating, closeTo(9.7, 0.01));
      expect(item.effectiveIsTv, isFalse);
      expect(item.coverUrl, 'https://img3.doubanio.com/test.jpg');
    });

    test('parses RatingDetail stats and type ranks', () {
      final detail = RatingDetail.fromJson({
        'stats': [0.01, 0.02, 0.05, 0.12, 0.80],
        'done_count': 1000,
        'wish_count': 200,
        'type_ranks': [
          {'rank': 0.99, 'type': '剧情片'}
        ],
      });
      expect(detail.stats.length, 5);
      expect(detail.stats[4], closeTo(0.80, 0.001));
      expect(detail.typeRanks.first.label, '好于 99% 剧情片');
    });

    test('parses nested search target item', () {
      final item = SubjectItem.fromJson({
        'layout': 'subject',
        'target_type': 'tv',
        'target': {
          'id': '35588177',
          'title': '漫长的季节',
          'rating': {'value': 9.4},
          'cover_url': 'https://img3.doubanio.com/tv.jpg',
        },
      });
      expect(item.id, '35588177');
      expect(item.effectiveIsTv, isTrue);
      expect(item.title, '漫长的季节');
    });
  });

  group('Motion primitives reused from nga-material', () {
    testWidgets('PressScale renders child cleanly', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PressScale(
              style: AppPress.card,
              child: Text('豆瓣酱'),
            ),
          ),
        ),
      );
      expect(find.text('豆瓣酱'), findsOneWidget);
    });

    test('ParallaxDepthPageTransitionsBuilder constructs safely', () {
      const builder = ParallaxDepthPageTransitionsBuilder();
      expect(builder, isA<PageTransitionsBuilder>());
    });
  });
}

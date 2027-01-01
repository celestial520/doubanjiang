import 'dart:async';

import 'package:doubanjiang/models/douban_models.dart';
import 'package:doubanjiang/providers/app_providers.dart';
import 'package:doubanjiang/services/douban_api.dart';
import 'package:doubanjiang/services/page_cache_service.dart';
import 'package:doubanjiang/ui/pages/profile_tab_page.dart';
import 'package:doubanjiang/widgets/douban_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StaticAuth extends AuthNotifier {
  _StaticAuth(super.api, DoubanUser? user) {
    state = user;
  }

  @override
  Future<void> refreshProfileIfNeeded({bool force = false}) async {}
}

class _PendingProfileApi extends DoubanApi {
  final Completer<(List<UserInterest>, int)> completer =
      Completer<(List<UserInterest>, int)>();

  @override
  Future<(List<UserInterest>, int)> fetchUserInterests(
    String uid, {
    String type = 'movie',
    String status = 'done',
    int start = 0,
    int count = 24,
  }) =>
      completer.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Compact Douban poster URL & decode sizing', () {
    test('downgrades l_ratio_poster / m_ratio_poster / l to s_ratio_poster',
        () {
      expect(
        SubjectItem.toCompactDoubanPosterUrl(
          'https://img9.doubanio.com/view/photo/l_ratio_poster/public/p12345.jpg',
        ),
        'https://img9.doubanio.com/view/photo/s_ratio_poster/public/p12345.jpg',
      );
      expect(
        SubjectItem.toCompactDoubanPosterUrl(
          'https://img1.doubanio.com/view/photo/m_ratio_poster/public/p12345.webp',
        ),
        'https://img1.doubanio.com/view/photo/s_ratio_poster/public/p12345.webp',
      );
      expect(
        SubjectItem.toCompactDoubanPosterUrl(
          'https://img2.doubanio.com/view/photo/l/public/p12345.jpg',
        ),
        'https://img2.doubanio.com/view/photo/s_ratio_poster/public/p12345.jpg',
      );
      expect(
        SubjectItem.toCompactDoubanPosterUrl('https://example.com/poster.jpg'),
        'https://example.com/poster.jpg',
      );
    });
  });

  group('ProfileTabPage disk SWR cache & fast poster rendering', () {
    test('PageCacheService persists and synchronously restores profile interests with subjects',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final cache1 = PageCacheService(prefs);
      await cache1.saveProfileInterests(
        '149783054_movie_done',
        ProfileInterestsCacheEntry(
          items: const [
            UserInterest(
              status: 'done',
              rating: 5,
              subject: SubjectItem(
                id: '1292052',
                type: 'movie',
                title: '肖申克的救赎',
                coverUrl:
                    'https://img9.doubanio.com/view/photo/l_ratio_poster/public/p480747492.jpg',
              ),
            ),
          ],
          total: 619,
          savedAt: DateTime.now(),
        ),
      );

      // Fresh instance simulates cold start reading from SharedPreferences.
      final cache2 = PageCacheService(prefs);
      final restored = cache2.loadProfileInterestsSync('149783054_movie_done');
      expect(restored, isNotNull);
      expect(restored!.total, 619);
      expect(restored.items.first.subject?.title, '肖申克的救赎');
      expect(
        restored.items.first.subject?.thumbCoverUrl,
        contains('/s_ratio_poster/'),
      );
    });

    testWidgets(
        'ProfileTabPage shows cached posters immediately on frame 1 with compact URL & decodeWidth',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final cache = PageCacheService(prefs);
      await cache.saveProfileInterests(
        '149783054_movie_done',
        ProfileInterestsCacheEntry(
          items: const [
            UserInterest(
              status: 'done',
              rating: 5,
              subject: SubjectItem(
                id: '36000001',
                type: 'movie',
                title: '欢迎来龙餐馆',
                coverUrl:
                    'https://img9.doubanio.com/view/photo/l_ratio_poster/public/p99999.jpg',
              ),
            ),
          ],
          total: 619,
          savedAt: DateTime.now(),
        ),
      );

      final api = _PendingProfileApi();
      const user = DoubanUser(
        uid: '149783054',
        name: 'Aragaki Yui',
        cookies: 'dbcl2="149783054:abc"; ck=1234',
        ck: '1234',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            pageCacheProvider.overrideWithValue(cache),
            doubanApiProvider.overrideWithValue(api),
            authProvider.overrideWith((ref) => _StaticAuth(api, user)),
          ],
          child: const MaterialApp(home: ProfileTabPage()),
        ),
      );
      await tester.pump();

      // Visible on frame 1 even while network request is still pending.
      expect(find.text('欢迎来龙餐馆'), findsOneWidget);
      expect(find.text('看过 (619)'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      final img = tester.widget<DoubanImage>(find.byType(DoubanImage).first);
      expect(img.url, contains('/s_ratio_poster/'));
      expect(img.decodeWidth, 140);

      api.completer.complete((const <UserInterest>[], 619));
      await tester.pump();
    });
  });
}

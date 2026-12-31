import 'package:doubanjiang/models/douban_models.dart';
import 'package:doubanjiang/providers/app_providers.dart';
import 'package:doubanjiang/providers/user_interests_provider.dart';
import 'package:doubanjiang/services/app_settings.dart';
import 'package:doubanjiang/services/auth_storage.dart';
import 'package:doubanjiang/services/douban_api.dart';
import 'package:doubanjiang/services/page_cache_service.dart';
import 'package:doubanjiang/ui/pages/trailer_player_page.dart';
import 'package:doubanjiang/widgets/douban_widgets.dart';
import 'package:doubanjiang/widgets/subject_quick_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeDoubanApi extends DoubanApi {
  final List<String> calls = [];
  bool shouldFailSubmit = false;
  bool shouldFailRemove = false;

  @override
  Future<(List<UserInterest>, int)> fetchUserInterests(
    String uid, {
    required String type,
    required String status,
    int start = 0,
    int count = 20,
  }) async {
    return (const <UserInterest>[], 0);
  }

  @override
  Future<bool> submitInterest({
    required String subjectId,
    required String status,
    int rating = 0,
    String comment = '',
    String tags = '',
  }) async {
    calls.add('submit:$subjectId:$status:$rating');
    if (shouldFailSubmit) throw StateError('network error');
    return true;
  }

  @override
  Future<bool> removeInterest(String subjectId) async {
    calls.add('remove:$subjectId');
    if (shouldFailRemove) throw StateError('remove failed');
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PageCacheService SWR disk & memory cache', () {
    test('persists and synchronously loads Movie/TV/Rank home snapshots',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final cache = PageCacheService(prefs);

      expect(cache.loadMovieHomeSync(), isNull);

      const movie = SubjectItem(
        id: '35503073',
        type: 'movie',
        title: '欢迎来龙餐馆',
        rating: 8.7,
        cardSubtitle: '中国大陆 / 剧情 战争',
      );
      const board = RankBoard(
        id: 'movie_weekly_best',
        title: '一周口碑电影榜',
        itemsCount: 10,
        previewItems: [movie],
      );

      await cache.saveMovieHome(
        const MovieHomeSnapshot(
          showing: [movie],
          showingTotal: 42,
          rankBoards: [board],
        ),
      );

      final loaded = cache.loadMovieHomeSync();
      expect(loaded, isNotNull);
      expect(loaded!.showing.length, 1);
      expect(loaded.showing.first.id, '35503073');
      expect(loaded.showing.first.rating, closeTo(8.7, 0.01));
      expect(loaded.showingTotal, 42);
      expect(loaded.rankBoards.first.title, '一周口碑电影榜');

      await cache.saveTvHome(
        'tv_hot',
        const TvHomeSnapshot(tvHot: [movie], tvHotTotal: 18),
      );
      expect(cache.loadTvHomeSync('tv_hot')?.tvHotTotal, 18);

      await cache.saveRankHome(
        const RankHomeSnapshot(movieRanks: [board]),
      );
      expect(cache.loadRankHomeSync()?.movieRanks.length, 1);
    });

    test('caches and invalidates SubjectDetailCacheEntry in memory', () {
      final cache = PageCacheService();
      const item = SubjectItem(id: '1292052', type: 'movie', title: '肖申克的救赎');
      cache.putSubjectDetail(
        '1292052',
        SubjectDetailCacheEntry(item: item, savedAt: DateTime.now()),
      );
      expect(cache.getSubjectDetail('1292052')?.item.title, '肖申克的救赎');
      cache.invalidateSubjectDetail('1292052');
      expect(cache.getSubjectDetail('1292052'), isNull);
    });
  });

  group('Sync cold-start preloading', () {
    test('AppSettings.loadSync and AuthStorage.loadUserSync restore state',
        () async {
      SharedPreferences.setMockInitialValues({});
      await const AppSettings(
        themeMode: ThemeMode.dark,
        doubanApiRoute: DoubanApiRoute.custom,
        customApiBaseUrl: 'https://proxy.example.com/rexxar/api/v2',
      ).save();
      await AuthStorage.saveUser(
        const DoubanUser(
          uid: '998877',
          name: '影迷小王',
          cookies: 'dbcl2="998877:tok"; ck=Xy12',
          ck: 'Xy12',
        ),
      );

      final prefs = await SharedPreferences.getInstance();
      final settings = AppSettings.loadSync(prefs);
      final user = AuthStorage.loadUserSync(prefs);

      expect(settings.themeMode, ThemeMode.dark);
      expect(
        settings.effectiveDoubanBaseUrl,
        'https://proxy.example.com/rexxar/api/v2',
      );
      expect(user?.uid, '998877');
      expect(user?.ck, 'Xy12');
    });
  });

  group('UserInterestsNotifier & quick actions', () {
    test('quickToggleWish toggles optimistically and rolls back on error',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final api = _FakeDoubanApi();
      const user = DoubanUser(
        uid: '1001',
        name: '测试',
        cookies: 'dbcl2="1001:abc"; ck=1234',
        ck: '1234',
      );
      final notifier = UserInterestsNotifier(
        api,
        prefs: prefs,
        initialUser: user,
      );

      // One-tap wish -> marked
      final added = await notifier.quickToggleWish('35503073');
      expect(added, isTrue);
      expect(notifier.state['35503073']?.status, 'wish');
      expect(api.calls, contains('submit:35503073:wish:0'));

      // Second tap -> removed
      final afterSecond = await notifier.quickToggleWish('35503073');
      expect(afterSecond, isFalse);
      expect(notifier.state['35503073'], isNull);
      expect(api.calls, contains('remove:35503073'));

      // Error rollback
      api.shouldFailSubmit = true;
      await expectLater(
        () => notifier.quickToggleWish('35503073'),
        throwsStateError,
      );
      expect(notifier.state['35503073'], isNull);
    });

    testWidgets(
        'QuickInterestActions one-taps wish and opens RatingDialogSheet on done',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final api = _FakeDoubanApi();
      const user = DoubanUser(
        uid: '1002',
        name: '影迷',
        cookies: 'dbcl2="1002:tok"; ck=abcd',
        ck: 'abcd',
      );
      await AuthStorage.saveUser(user);

      const item = SubjectItem(
        id: '35503073',
        type: 'movie',
        title: '欢迎来龙餐馆',
        rating: 8.7,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            doubanApiProvider.overrideWithValue(api),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: Center(child: QuickInterestActions(item: item)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('想看'), findsOneWidget);
      expect(find.text('已看'), findsOneWidget);

      // Tap 想看 -> one-tap mark without opening dialog
      await tester.tap(find.text('想看'));
      await tester.pumpAndSettle();
      expect(find.text('已想看'), findsOneWidget);
      expect(find.byType(RatingDialogSheet), findsNothing);

      // Tap 已看 -> opens RatingDialogSheet
      await tester.tap(find.text('已看'));
      await tester.pumpAndSettle();
      expect(find.byType(RatingDialogSheet), findsOneWidget);
      expect(find.text('保存评分'), findsOneWidget);
    });

    testWidgets('PosterGridCard renders 已看 corner badge from provider',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final api = _FakeDoubanApi();
      const user = DoubanUser(
        uid: '1003',
        name: '影迷',
        cookies: 'dbcl2="1003:tok"; ck=abcd',
        ck: 'abcd',
      );
      await AuthStorage.saveUser(user);

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          doubanApiProvider.overrideWithValue(api),
        ],
      );
      addTearDown(container.dispose);

      await container.read(userInterestsProvider.notifier).submitInterest(
            subjectId: '1292052',
            status: 'done',
            rating: 5,
          );

      const item = SubjectItem(
        id: '1292052',
        type: 'movie',
        title: '肖申克的救赎',
        rating: 9.7,
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 120,
                height: 220,
                child: PosterGridCard(item: item, onTap: () {}),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('已看 5★'), findsOneWidget);
    });
  });

  group('TrailerPlayerPage fallback handling', () {
    testWidgets('shows friendly error & browser fallback when videoUrl is empty',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: TrailerPlayerPage(
            trailers: [
              TrailerItem(id: '1', title: '官方预告', videoUrl: ''),
            ],
            subjectTitle: '欢迎来龙餐馆',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('官方预告'), findsOneWidget);
      expect(find.text('该预告片暂无可播放的视频地址'), findsOneWidget);
      expect(find.text('浏览器打开'), findsOneWidget);
    });
  });
}

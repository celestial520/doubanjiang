import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:doubanjiang/models/douban_models.dart';
import 'package:doubanjiang/providers/app_providers.dart';
import 'package:doubanjiang/providers/user_interests_provider.dart';
import 'package:doubanjiang/services/douban_api.dart';
import 'package:doubanjiang/services/page_cache_service.dart';
import 'package:doubanjiang/ui/pages/collection_detail_page.dart';
import 'package:doubanjiang/ui/pages/subject_detail_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FnAdapter implements HttpClientAdapter {
  _FnAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);

  @override
  void close({bool force = false}) {}
}

class _ParallelDetailApi extends DoubanApi {
  final Completer<SubjectItem> detailCompleter = Completer<SubjectItem>();
  bool ratingStarted = false;
  bool creditsStarted = false;
  bool commentsStarted = false;

  @override
  Future<SubjectItem> fetchSubjectDetail(String type, String id) =>
      detailCompleter.future;

  @override
  Future<RatingDetail> fetchSubjectRating(String type, String id) async {
    ratingStarted = true;
    return const RatingDetail(doneCount: 100);
  }

  @override
  Future<List<CreditItem>> fetchSubjectCredits(String type, String id) async {
    creditsStarted = true;
    return const [];
  }

  @override
  Future<List<PhotoItem>> fetchSubjectPhotos(
    String type,
    String id, {
    int start = 0,
    int count = 20,
  }) async =>
      const [];

  @override
  Future<List<TrailerItem>> fetchSubjectTrailers(
    String type,
    String id,
  ) async =>
      const [];

  @override
  Future<(List<ShortComment>, int)> fetchSubjectInterests(
    String type,
    String id, {
    int start = 0,
    int count = 20,
    String orderBy = 'hot',
  }) async {
    commentsStarted = true;
    return (const <ShortComment>[], 0);
  }

  @override
  Future<(List<ReviewItem>, int)> fetchSubjectReviews(
    String type,
    String id, {
    int start = 0,
    int count = 10,
  }) async =>
      (const <ReviewItem>[], 0);

  @override
  Future<List<SubjectItem>> fetchRecommendations(
    String type,
    String id, {
    int count = 10,
  }) async =>
      const [];
}

class _CollectionFakeApi extends DoubanApi {
  final Completer<CollectionPageResult> pageCompleter =
      Completer<CollectionPageResult>();

  @override
  Future<CollectionPageResult> fetchCollection(
    String collectionId, {
    int start = 0,
    int count = 18,
    bool forceRefresh = false,
  }) =>
      pageCompleter.future;
}

class _CountingInterestsApi extends DoubanApi {
  int fetchCalls = 0;

  @override
  Future<(List<UserInterest>, int)> fetchUserInterests(
    String uid, {
    String type = 'movie',
    String status = 'done',
    int start = 0,
    int count = 24,
  }) async {
    fetchCalls++;
    return (const <UserInterest>[], 0);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DoubanApi caching & in-flight deduplication', () {
    test('coalesces concurrent fetchMovieModules calls and serves short TTL cache',
        () async {
      int networkCalls = 0;
      final dio = Dio(BaseOptions(baseUrl: 'https://m.douban.com/rexxar/api/v2'));
      dio.httpClientAdapter = _FnAdapter((opts) async {
        networkCalls++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return ResponseBody.fromString(
          jsonEncode({
            'modules': [
              {
                'key': 'selected_collections',
                'data': {
                  'selected_collections': [
                    {'id': 'movie_top250', 'title': '豆瓣电影 Top250'},
                  ],
                },
              },
            ],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final api = DoubanApi(dio: dio);
      final results = await Future.wait([
        api.fetchMovieModules(),
        api.fetchMovieModules(),
      ]);
      expect(networkCalls, 1);
      expect(results[0].rankBoards.first.id, 'movie_top250');

      // Second call within TTL hits memory cache
      final cached = await api.fetchMovieModules();
      expect(networkCalls, 1);
      expect(cached.rankBoards.first.id, 'movie_top250');

      // forceRefresh bypasses cache
      await api.fetchMovieModules(forceRefresh: true);
      expect(networkCalls, 2);

      // setBaseUrl invalidates memory cache
      api.setBaseUrl('https://proxy.example.com/rexxar/api/v2');
      await api.fetchMovieModules();
      expect(networkCalls, 3);
    });
  });

  group('DoubanApi.voteShortComment unvote handling', () {
    test('succeeds when unvote endpoint returns updated count', () async {
      final requestedUrls = <String>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://m.douban.com/rexxar/api/v2'));
      dio.httpClientAdapter = _FnAdapter((opts) async {
        requestedUrls.add(opts.uri.toString());
        if (opts.uri.path.endsWith('/interest/4311967539/unvote')) {
          return ResponseBody.fromString(
            jsonEncode({'r': 0, 'vote_count': 621, 'is_voted': false}),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        return ResponseBody.fromString('not found', 404);
      });
      final api = DoubanApi(dio: dio)
        ..setAuth(cookies: 'dbcl2="149783054:abc"; ck=1234', ck: '1234');

      final res = await api.voteShortComment(
        subjectId: '36000002',
        commentId: '4311967539',
        currentVoteCount: 622,
        currentlyVoted: true,
        subjectType: 'movie',
      );
      expect(res.isVoted, isFalse);
      expect(res.voteCount, 621);
      expect(
        requestedUrls.first,
        contains('/movie/36000002/interest/4311967539/unvote'),
      );
    });

    test('throws clear message when Douban web endpoints reject unvote',
        () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://m.douban.com/rexxar/api/v2'));
      dio.httpClientAdapter = _FnAdapter((_) async {
        return ResponseBody.fromString('not found', 404);
      });
      final api = DoubanApi(dio: dio)
        ..setAuth(cookies: 'dbcl2="149783054:abc"; ck=1234', ck: '1234');

      await expectLater(
        () => api.voteShortComment(
          subjectId: '36000002',
          commentId: '4311967539',
          currentVoteCount: 622,
          currentlyVoted: true,
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('暂不支持取消短评点赞'),
          ),
        ),
      );
    });
  });

  group('UserInterestsNotifier cold-start cooldown', () {
    test('skips redundant startup sync within cooldown when local cache exists',
        () async {
      const uid = '149783054';
      SharedPreferences.setMockInitialValues({
        'douban_user_interests_v1_$uid': jsonEncode({
          '1292052': {'status': 'done', 'rating': 5},
        }),
        'douban_user_interests_last_sync_v1_$uid':
            DateTime.now().millisecondsSinceEpoch,
      });
      final prefs = await SharedPreferences.getInstance();
      final api = _CountingInterestsApi();
      final notifier = UserInterestsNotifier(
        api,
        prefs: prefs,
        initialUser: const DoubanUser(uid: uid, name: 'Test', cookies: 'dbcl2="149783054:abc"'),
        startupSyncDelay: Duration.zero,
        syncCooldown: const Duration(minutes: 5),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(notifier.state['1292052']?.status, 'done');
      expect(api.fetchCalls, 0);

      // forceFull bypasses cooldown
      await notifier.syncFromServer(uid, forceFull: true);
      expect(api.fetchCalls, 6);
      notifier.dispose();
    });
  });

  group('Page loading speed optimizations (widgets)', () {
    testWidgets(
        'SubjectDetailPage fires secondary sections concurrently before detail returns',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final api = _ParallelDetailApi();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            doubanApiProvider.overrideWithValue(api),
          ],
          child: const MaterialApp(
            home: SubjectDetailPage(
              subjectId: '36000002',
              subjectType: 'movie',
              initialItem: SubjectItem(
                id: '36000002',
                type: 'movie',
                title: '以他人之名',
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Secondary APIs must already be in flight while detail is still pending!
      expect(api.ratingStarted, isTrue);
      expect(api.creditsStarted, isTrue);
      expect(api.commentsStarted, isTrue);

      api.detailCompleter.complete(
        const SubjectItem(
          id: '36000002',
          type: 'movie',
          title: '以他人之名',
          rating: 8.4,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('以他人之名'), findsWidgets);
    });

    testWidgets(
        'CollectionDetailPage renders cached items immediately without spinner while refreshing',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final cache = PageCacheService(prefs);
      cache.putCollection(
        'movie_top250',
        CollectionCacheEntry(
          items: const [
            SubjectItem(
              id: '1292052',
              type: 'movie',
              title: '肖申克的救赎',
              rating: 9.7,
            ),
          ],
          total: 250,
          savedAt: DateTime.now(),
        ),
      );
      final api = _CollectionFakeApi();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            pageCacheProvider.overrideWithValue(cache),
            doubanApiProvider.overrideWithValue(api),
          ],
          child: const MaterialApp(
            home: CollectionDetailPage(
              collectionId: 'movie_top250',
              title: '豆瓣电影 Top250',
              showRank: true,
            ),
          ),
        ),
      );
      await tester.pump();

      // Even before network completes, cached movie is immediately visible!
      expect(find.text('肖申克的救赎'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      api.pageCompleter.complete(
        const CollectionPageResult(
          items: [
            SubjectItem(
              id: '1292052',
              type: 'movie',
              title: '肖申克的救赎',
              rating: 9.7,
            ),
            SubjectItem(
              id: '1291546',
              type: 'movie',
              title: '霸王别姬',
              rating: 9.6,
            ),
          ],
          total: 250,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('霸王别姬'), findsOneWidget);
    });
  });
}

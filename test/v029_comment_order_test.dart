import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:doubanjiang/models/douban_models.dart';
import 'package:doubanjiang/providers/app_providers.dart';
import 'package:doubanjiang/services/douban_api.dart';
import 'package:doubanjiang/ui/pages/subject_detail_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CommentOrderFakeApi extends DoubanApi {
  final List<String> orderRequests = [];
  bool failLatest = false;

  @override
  Future<SubjectItem> fetchSubjectDetail(String type, String id) async {
    return SubjectItem(
      id: id,
      type: type,
      title: '以他人之名',
      year: '2026',
      rating: 8.4,
      ratingCount: 52000,
    );
  }

  @override
  Future<RatingDetail> fetchSubjectRating(String type, String id) async =>
      const RatingDetail(doneCount: 57000);

  @override
  Future<List<CreditItem>> fetchSubjectCredits(String type, String id) async =>
      const [];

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
    orderRequests.add(orderBy);
    if (orderBy == 'latest') {
      if (failLatest) throw StateError('network error');
      return (
        [
          const ShortComment(
            id: 'c_latest_1',
            userName: '最新用户',
            comment: '刚刚看完的最新短评内容',
            ratingValue: 4,
            voteCount: 1,
            createTime: '2026-12-31 12:00:00',
          ),
        ],
        17351,
      );
    }
    return (
      [
        const ShortComment(
          id: 'c_hot_1',
          userName: '热门用户',
          comment: '高赞热门短评内容',
          ratingValue: 5,
          voteCount: 621,
          createTime: '2026-12-12 10:00:00',
        ),
      ],
      17351,
    );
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

class _DioMockAdapter implements HttpClientAdapter {
  _DioMockAdapter(this.handler);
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const subject = SubjectItem(
    id: '36000002',
    type: 'movie',
    title: '以他人之名',
    year: '2026',
  );

  Future<void> pumpPage(
    WidgetTester tester,
    _CommentOrderFakeApi api,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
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
            initialItem: subject,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('tapping 最新 and 热门 switches comment list reliably',
      (tester) async {
    final api = _CommentOrderFakeApi();
    await pumpPage(tester, api);

    await tester.scrollUntilVisible(find.text('最新'), 300);
    await tester.pumpAndSettle();

    expect(find.text('高赞热门短评内容'), findsOneWidget);
    expect(api.orderRequests, ['hot']);

    await tester.tap(find.text('最新'));
    await tester.pumpAndSettle();

    expect(api.orderRequests, ['hot', 'latest']);
    expect(find.text('刚刚看完的最新短评内容'), findsOneWidget);

    await tester.tap(find.text('热门'));
    await tester.pumpAndSettle();

    expect(api.orderRequests, ['hot', 'latest', 'hot']);
    expect(find.text('高赞热门短评内容'), findsOneWidget);
  });

  testWidgets('failed switch rolls back order and shows error SnackBar',
      (tester) async {
    final api = _CommentOrderFakeApi()..failLatest = true;
    await pumpPage(tester, api);

    await tester.scrollUntilVisible(find.text('最新'), 300);
    await tester.pumpAndSettle();

    await tester.tap(find.text('最新'));
    await tester.pumpAndSettle();

    expect(find.text('切换短评排序失败，请重试'), findsOneWidget);
    expect(find.text('高赞热门短评内容'), findsOneWidget);
  });

  test('fetchSubjectInterests sends status=done, referer, and falls back latest -> time',
      () async {
    final seenOrders = <String>[];
    String? seenStatus;
    String? seenReferer;

    final dio = Dio(BaseOptions(baseUrl: 'https://m.douban.com/rexxar/api/v2'));
    dio.httpClientAdapter = _DioMockAdapter((opts) async {
      final order = opts.queryParameters['order_by']?.toString() ?? '';
      seenOrders.add(order);
      seenStatus = opts.queryParameters['status']?.toString();
      seenReferer = opts.headers['Referer']?.toString();
      if (order == 'latest') {
        return ResponseBody.fromString('{"msg":"invalid"}', 400);
      }
      return ResponseBody.fromString(
        jsonEncode({
          'total': 1,
          'interests': [
            {
              'id': '1',
              'comment': '回退到 time 排序的短评',
              'user': {'name': '测试用户'},
              'vote_count': 2,
              'create_time': '2026-12-31 11:00:00',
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
    final (list, total) = await api.fetchSubjectInterests(
      'movie',
      '36000002',
      orderBy: 'latest',
    );
    expect(seenOrders, ['latest', 'time']);
    expect(seenStatus, 'done');
    expect(seenReferer, 'https://m.douban.com/movie/subject/36000002/');
    expect(total, 1);
    expect(list.first.comment, '回退到 time 排序的短评');
  });
}

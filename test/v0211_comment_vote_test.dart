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

class _VoteMockAdapter implements HttpClientAdapter {
  _VoteMockAdapter(this.handler);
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

class _VoteFakeApi extends DoubanApi {
  final List<String> votedIds = [];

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
    return (
      [
        const ShortComment(
          id: '4311967539',
          userName: '瞧那僧',
          comment: '西班牙王反转的又一力作',
          ratingValue: 4,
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

  @override
  Future<({int voteCount, bool isVoted})> voteShortComment({
    required String subjectId,
    required String commentId,
    required int currentVoteCount,
    bool currentlyVoted = false,
    String subjectType = 'movie',
  }) async {
    votedIds.add('$subjectId:$commentId');
    return (
      voteCount: currentlyVoted ? currentVoteCount - 1 : currentVoteCount + 1,
      isVoted: !currentlyVoted,
    );
  }
}

class _VoteStaticAuth extends AuthNotifier {
  _VoteStaticAuth(super.api, DoubanUser? user) {
    state = user;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const subject = SubjectItem(
    id: '36000002',
    type: 'movie',
    title: '以他人之名',
    year: '2026',
  );

  const user = DoubanUser(
    uid: '149783054',
    name: 'Aragaki Yui',
    cookies: 'dbcl2="149783054:abc"; ck=1234',
    ck: '1234',
  );

  group('DoubanApi.voteShortComment & ShortComment.fromJson', () {
    test('ShortComment.fromJson parses is_voted and copyWith updates vote state',
        () {
      final c = ShortComment.fromJson({
        'id': '4311967539',
        'comment': '很不错',
        'vote_count': 18,
        'is_voted': true,
        'user': {'name': '豆友A'},
      });
      expect(c.isVoted, isTrue);
      expect(c.voteCount, 18);

      final updated = c.copyWith(voteCount: 19, isVoted: false);
      expect(updated.voteCount, 19);
      expect(updated.isVoted, isFalse);
    });

    test('posts to /j/comment/vote with id & ck and parses server count',
        () async {
      RequestOptions? captured;
      final dio = Dio();
      dio.httpClientAdapter = _VoteMockAdapter((opts) async {
        captured = opts;
        return ResponseBody.fromString(
          jsonEncode({'r': 0, 'count': 622}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final api = DoubanApi(dio: dio)
        ..setAuth(cookies: 'dbcl2="149783054:abc"; ck=1234', ck: '1234');

      final res = await api.voteShortComment(
        subjectId: '36000002',
        commentId: '4311967539',
        currentVoteCount: 621,
      );
      expect(
        captured?.uri.toString(),
        'https://movie.douban.com/j/comment/vote',
      );
      expect(captured?.data, {'id': '4311967539', 'ck': '1234'});
      expect(res.voteCount, 622);
      expect(res.isVoted, isTrue);
    });

    test('throws StateError when server returns non-zero r with msg', () async {
      final dio = Dio();
      dio.httpClientAdapter = _VoteMockAdapter((_) async {
        return ResponseBody.fromString(
          jsonEncode({'r': 1, 'msg': '不能重复点赞'}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final api = DoubanApi(dio: dio)
        ..setAuth(cookies: 'dbcl2="149783054:abc"; ck=1234', ck: '1234');

      await expectLater(
        () => api.voteShortComment(
          subjectId: '36000002',
          commentId: '4311967539',
          currentVoteCount: 621,
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('不能重复点赞'),
          ),
        ),
      );
    });
  });

  group('SubjectDetailPage comment vote widget interaction', () {
    Future<void> pumpDetail(
      WidgetTester tester,
      _VoteFakeApi api, {
      DoubanUser? authUser,
    }) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            doubanApiProvider.overrideWithValue(api),
            authProvider.overrideWith((ref) => _VoteStaticAuth(api, authUser)),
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
      await tester.scrollUntilVisible(find.text('621'), 300);
      await tester.pumpAndSettle();
    }

    testWidgets('logged-in user tapping vote icon updates count & highlights icon',
        (tester) async {
      final api = _VoteFakeApi();
      await pumpDetail(tester, api, authUser: user);

      expect(find.byIcon(Icons.thumb_up_outlined), findsOneWidget);
      expect(find.text('621'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.thumb_up_outlined));
      await tester.pumpAndSettle();

      expect(api.votedIds, ['36000002:4311967539']);
      expect(find.byIcon(Icons.thumb_up_rounded), findsOneWidget);
      expect(find.text('622'), findsOneWidget);
    });

    testWidgets('logged-out user tapping vote icon sees login prompt',
        (tester) async {
      final api = _VoteFakeApi();
      await pumpDetail(tester, api, authUser: null);

      await tester.tap(find.byIcon(Icons.thumb_up_outlined));
      await tester.pumpAndSettle();

      expect(find.text('需要登录豆瓣账号'), findsOneWidget);
      expect(api.votedIds, isEmpty);
    });
  });
}

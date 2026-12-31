import 'package:doubanjiang/models/douban_models.dart';
import 'package:doubanjiang/providers/app_providers.dart';
import 'package:doubanjiang/services/douban_api.dart';
import 'package:doubanjiang/ui/pages/subject_detail_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _DetailFakeApi extends DoubanApi {
  final List<String> calls = [];

  @override
  Future<SubjectItem> fetchSubjectDetail(String type, String id) async {
    return SubjectItem(
      id: id,
      type: type,
      title: '梦响年代',
      originalTitle: 'Slowly and Intensely',
      year: '2026',
      rating: 8.6,
      ratingCount: 12345,
      genres: const ['剧情', '爱情'],
      countries: const ['韩国'],
      intro: '测试简介',
    );
  }

  @override
  Future<RatingDetail> fetchSubjectRating(String type, String id) async {
    return const RatingDetail(doneCount: 12345);
  }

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
  }) async =>
      (const <ShortComment>[], 0);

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
  Future<(List<UserInterest>, int)> fetchUserInterests(
    String uid, {
    required String type,
    required String status,
    int start = 0,
    int count = 20,
  }) async =>
      (const <UserInterest>[], 0);

  @override
  Future<bool> submitInterest({
    required String subjectId,
    required String status,
    int rating = 0,
    String comment = '',
    String tags = '',
  }) async {
    calls.add('submit:$subjectId:$status');
    return true;
  }

  @override
  Future<bool> removeInterest(String subjectId) async {
    calls.add('remove:$subjectId');
    return true;
  }
}

class _StaticAuthNotifier extends AuthNotifier {
  _StaticAuthNotifier(super.api, DoubanUser? user) {
    state = user;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const subject = SubjectItem(
    id: '36000001',
    type: 'tv',
    title: '梦响年代',
    year: '2026',
  );

  const testUser = DoubanUser(
    uid: '149783054',
    name: 'Aragaki Yui',
    cookies: 'dbcl2="149783054:abc"; ck=1234',
    ck: '1234',
  );

  Future<void> pumpDetailPage(
    WidgetTester tester, {
    required _DetailFakeApi api,
    DoubanUser? user,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          doubanApiProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _StaticAuthNotifier(api, user)),
        ],
        child: const MaterialApp(
          home: SubjectDetailPage(
            subjectId: '36000001',
            subjectType: 'tv',
            initialItem: subject,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
      'tapping 想看 directly toggles wish without opening RatingDialogSheet',
      (tester) async {
    final api = _DetailFakeApi();
    await pumpDetailPage(tester, api: api, user: testUser);

    expect(find.text('想看'), findsOneWidget);
    expect(find.text('保存评分'), findsNothing);

    // First tap: directly marks wish with NO confirmation sheet.
    await tester.tap(find.text('想看'));
    await tester.pumpAndSettle();

    expect(api.calls, ['submit:36000001:wish']);
    expect(find.text('保存评分'), findsNothing);
    expect(find.text('已想看'), findsOneWidget);
    expect(find.text('已加入想看'), findsOneWidget);

    // Second tap: directly removes wish with NO confirmation sheet.
    await tester.tap(find.text('已想看'));
    await tester.pumpAndSettle();

    expect(api.calls, ['submit:36000001:wish', 'remove:36000001']);
    expect(find.text('保存评分'), findsNothing);
    expect(find.text('想看'), findsOneWidget);
    expect(find.text('已取消想看'), findsOneWidget);
  });

  testWidgets('tapping 看过 still opens RatingDialogSheet', (tester) async {
    final api = _DetailFakeApi();
    await pumpDetailPage(tester, api: api, user: testUser);

    await tester.tap(find.text('看过'));
    await tester.pumpAndSettle();

    expect(find.text('保存评分'), findsOneWidget);
  });

  testWidgets('unauthenticated user tapping 想看 still gets login prompt',
      (tester) async {
    final api = _DetailFakeApi();
    await pumpDetailPage(tester, api: api, user: null);

    await tester.tap(find.text('想看'));
    await tester.pumpAndSettle();

    expect(find.text('需要登录豆瓣账号'), findsOneWidget);
    expect(api.calls, isEmpty);
  });
}

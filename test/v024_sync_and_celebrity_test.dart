import 'package:doubanjiang/models/douban_models.dart';
import 'package:doubanjiang/providers/app_providers.dart';
import 'package:doubanjiang/providers/user_interests_provider.dart';
import 'package:doubanjiang/services/douban_api.dart';
import 'package:doubanjiang/ui/pages/celebrity_detail_page.dart';
import 'package:doubanjiang/widgets/subject_quick_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PaginatedMockDoubanApi extends DoubanApi {
  final List<String> fetchedPages = [];
  final List<String> workSortCalls = [];

  @override
  Future<(List<UserInterest>, int)> fetchUserInterests(
    String uid, {
    required String type,
    required String status,
    int start = 0,
    int count = 20,
  }) async {
    fetchedPages.add('$type:$status:$start');
    if (type == 'movie' && status == 'done') {
      // Simulate 120 historical watched movies across 3 pages (0, 50, 100)
      const total = 120;
      if (start >= total) return (const <UserInterest>[], total);
      final end = (start + count).clamp(0, total);
      final list = <UserInterest>[];
      for (var i = start; i < end; i++) {
        list.add(
          UserInterest(
            status: 'done',
            rating: i == 115 ? 5 : 4,
            subject: SubjectItem(
              id: i == 115 ? '1292052' : 'm_$i',
              type: 'movie',
              title: i == 115 ? '肖申克的救赎' : 'Movie $i',
            ),
          ),
        );
      }
      return (list, total);
    }
    return (const <UserInterest>[], 0);
  }

  @override
  Future<CelebrityDetail> fetchCelebrityDetail(String id) async {
    return const CelebrityDetail(
      id: '1325700',
      name: '沈腾',
      latinName: 'Teng Shen',
      birthday: '1979-10-23',
      birthplace: '中国,黑龙江,齐齐哈尔',
      professions: ['演员', '导演'],
      intro: '中国内地男演员、导演。',
    );
  }

  @override
  Future<(List<CelebrityWork>, int)> fetchCelebrityWorks(
    String id, {
    int start = 0,
    int count = 20,
    String sortBy = 'vote',
    String? fallbackName,
  }) async {
    workSortCalls.add(sortBy);
    if (start > 0) return (const <CelebrityWork>[], 2);
    final works = sortBy == 'vote'
        ? const [
            CelebrityWork(
              subject: SubjectItem(
                id: '35503073',
                type: 'movie',
                title: '欢迎来龙餐馆',
                rating: 8.7,
                year: '2026',
                cardSubtitle: '中国大陆 / 剧情 战争',
              ),
              roles: ['演员'],
            ),
            CelebrityWork(
              subject: SubjectItem(
                id: '25964071',
                type: 'movie',
                title: '夏洛特烦恼',
                rating: 7.9,
                year: '2015',
              ),
              roles: ['演员'],
            ),
          ]
        : const [
            CelebrityWork(
              subject: SubjectItem(
                id: '35503073',
                type: 'movie',
                title: '欢迎来龙餐馆',
                rating: 8.7,
                year: '2026',
              ),
              roles: ['演员'],
            ),
          ];
    return (works, works.length);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Full historical interest sync (Top 250 fix)', () {
    test('paginates all watched movies beyond 50 and skips full crawl when unchanged',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final api = _PaginatedMockDoubanApi();
      const user = DoubanUser(
        uid: '2026',
        name: '老影迷',
        cookies: 'dbcl2="2026:tok"; ck=abcd',
        ck: 'abcd',
      );

      final notifier = UserInterestsNotifier(
        api,
        prefs: prefs,
        initialUser: user,
        pageDelay: Duration.zero,
      );
      // Wait for initial async sync triggered in constructor
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Movie #115 (肖申克的救赎, well beyond page 1's 50) must be synced!
      expect(notifier.state.length, 120);
      expect(notifier.state['1292052']?.status, 'done');
      expect(notifier.state['1292052']?.rating, 5);
      expect(
        api.fetchedPages.where((e) => e.startsWith('movie:done:')).toList(),
        ['movie:done:0', 'movie:done:50', 'movie:done:100'],
      );

      // Subsequent sync when total (120) is unchanged should ONLY fetch page 0
      api.fetchedPages.clear();
      await notifier.syncFromServer('2026');
      expect(
        api.fetchedPages.where((e) => e.startsWith('movie:done:')).toList(),
        ['movie:done:0'],
      );
    });

    test('SubjectItem.fromJson parses done: true and outer interest fallback',
        () {
      final itemDone = SubjectItem.fromJson({
        'id': '1292052',
        'type': 'movie',
        'title': '肖申克的救赎',
        'done': true,
      });
      expect(itemDone.userInterest?.status, 'done');

      final itemOuterInterest = SubjectItem.fromJson({
        'interest': {
          'status': 'wish',
        },
        'target': {
          'id': '1291546',
          'type': 'movie',
          'title': '霸王别姬',
        },
      });
      expect(itemOuterInterest.userInterest?.status, 'wish');
    });

    testWidgets('SubjectPosterWithBadge displays 已看 corner badge',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final api = _PaginatedMockDoubanApi();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          doubanApiProvider.overrideWithValue(api),
        ],
      );
      addTearDown(container.dispose);

      const item = SubjectItem(
        id: '1292052',
        type: 'movie',
        title: '肖申克的救赎',
        userInterest: UserInterest(status: 'done', rating: 5),
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: SubjectPosterWithBadge(
                item: item,
                width: 74,
                height: 106,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('已看 5★'), findsOneWidget);
    });
  });

  group('CelebrityDetailPage & models', () {
    test('parses CelebrityDetail, CelebrityWork, and CreditItem uri id fallback',
        () {
      final credit = CreditItem.fromJson({
        'name': '沈腾',
        'uri': 'douban://douban.com/celebrity/1325700',
        'roles': ['演员'],
      });
      expect(credit.id, '1325700');

      final detail = CelebrityDetail.fromJson({
        'id': '1325700',
        'name': '沈腾',
        'latin_name': 'Teng Shen',
        'professions': ['演员', '导演'],
        'extra': {
          'info': [
            ['出生日期', '1979-10-23'],
            ['出生地', '黑龙江'],
          ],
        },
        'intro': '简介内容',
      });
      expect(detail.birthday, '1979-10-23');
      expect(detail.birthplace, '黑龙江');
      expect(detail.metaSummary, contains('演员 / 导演'));

      final work = CelebrityWork.fromJson({
        'roles': ['演员'],
        'subject': {
          'id': '35503073',
          'type': 'movie',
          'title': '欢迎来龙餐馆',
          'rating': {'value': 8.7},
        },
      });
      expect(work.subject.title, '欢迎来龙餐馆');
      expect(work.rolesLabel, '演员');
    });

    testWidgets('CelebrityDetailPage renders bio, works, and switches sort',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final api = _PaginatedMockDoubanApi();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            doubanApiProvider.overrideWithValue(api),
          ],
          child: const MaterialApp(
            home: CelebrityDetailPage(
              credit: CreditItem(
                id: '1325700',
                name: '沈腾',
                role: '演员',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('沈腾'), findsWidgets);
      expect(find.text('中国内地男演员、导演。'), findsOneWidget);
      expect(find.text('欢迎来龙餐馆'), findsOneWidget);
      expect(find.text('夏洛特烦恼'), findsOneWidget);
      expect(api.workSortCalls, ['vote']);

      await tester.tap(find.text('按时间'));
      await tester.pumpAndSettle();
      expect(api.workSortCalls, ['vote', 'time']);
      expect(find.text('欢迎来龙餐馆'), findsOneWidget);
      expect(find.text('夏洛特烦恼'), findsNothing);
    });
  });
}

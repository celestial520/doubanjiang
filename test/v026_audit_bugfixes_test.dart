import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:doubanjiang/models/douban_models.dart';
import 'package:doubanjiang/providers/user_interests_provider.dart';
import 'package:doubanjiang/services/douban_api.dart';
import 'package:doubanjiang/services/page_cache_service.dart';
import 'package:doubanjiang/services/webdav_service.dart';
import 'package:doubanjiang/ui/pages/trailer_player_page.dart';
import 'package:doubanjiang/widgets/subject_quick_actions.dart';

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this.handler);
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

class _ControllableInterestsApi extends DoubanApi {
  final List<String> syncedUids = [];
  Completer<void>? holdFirstUid;
  bool removeShouldFail = false;

  @override
  Future<(List<UserInterest>, int)> fetchUserInterests(
    String uid, {
    required String type,
    required String status,
    int start = 0,
    int count = 20,
  }) async {
    syncedUids.add(uid);
    if (uid == 'userA' && holdFirstUid != null && !holdFirstUid!.isCompleted) {
      await holdFirstUid!.future;
    }
    if (uid == 'userB' && type == 'movie' && status == 'done') {
      return (
        [
          const UserInterest(
            status: 'done',
            rating: 5,
            subject: SubjectItem(id: '999', title: 'B的电影', type: 'movie'),
          ),
        ],
        1,
      );
    }
    return (const <UserInterest>[], 0);
  }

  @override
  Future<bool> removeInterest(String subjectId) async {
    if (removeShouldFail) return false;
    return true;
  }
}

void main() {
  group('resolveEffectiveInterest & removed/logout guards', () {
    const staleItem = SubjectItem(
      id: '1292052',
      title: '肖申克的救赎',
      type: 'movie',
      userInterest: UserInterest(status: 'done', rating: 5),
    );

    test('returns null when subjectId is in removedIds even if item has stale interest',
        () {
      final res = resolveEffectiveInterest(
        staleItem,
        const {},
        isLoggedIn: true,
        removedIds: const {'1292052'},
      );
      expect(res, isNull);
    });

    test('returns null when logged out and interestsMap is empty', () {
      final res = resolveEffectiveInterest(
        staleItem,
        const {},
        isLoggedIn: false,
      );
      expect(res, isNull);
    });
  });

  group('UserInterestsNotifier reliability & auth-switch race fix', () {
    test('removeInterest throws when API returns false and preserves local state',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final api = _ControllableInterestsApi()..removeShouldFail = true;
      final notifier = UserInterestsNotifier(api, prefs: prefs);
      notifier.state = const {'100': UserInterest(status: 'wish')};

      await expectLater(
        () => notifier.removeInterest('100'),
        throwsA(isA<StateError>()),
      );
      expect(notifier.state['100']?.status, 'wish');
      expect(notifier.removedIds.contains('100'), isFalse);
    });

    test('removed subject cannot be resurrected by stale recordFromSubjects',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final api = _ControllableInterestsApi();
      final notifier = UserInterestsNotifier(
        api,
        prefs: prefs,
        initialUser: const DoubanUser(
          uid: 'u1',
          name: 'u1',
          cookies: 'dbcl2="u1:x"',
        ),
      );
      notifier.state = const {'100': UserInterest(status: 'wish')};
      await notifier.removeInterest('100');
      expect(notifier.state.containsKey('100'), isFalse);
      expect(notifier.removedIds.contains('100'), isTrue);

      notifier.recordFromSubjects(const [
        SubjectItem(
          id: '100',
          title: 'Stale',
          type: 'movie',
          userInterest: UserInterest(status: 'wish'),
        ),
      ]);
      expect(notifier.state.containsKey('100'), isFalse);
    });

    test('switching user while previous sync is in flight still syncs new user',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final blocker = Completer<void>();
      final api = _ControllableInterestsApi()..holdFirstUid = blocker;

      final notifier = UserInterestsNotifier(
        api,
        prefs: prefs,
        initialUser: const DoubanUser(
          uid: 'userA',
          name: 'A',
          cookies: 'dbcl2="userA:x"',
        ),
        pageDelay: Duration.zero,
      );

      // Give userA sync a microtask to enter in-flight state.
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // Switch immediately to userB while userA is still blocked.
      await notifier.onAuthChanged(
        const DoubanUser(uid: 'userB', name: 'B', cookies: 'dbcl2="userB:x"'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(api.syncedUids, contains('userB'));
      expect(notifier.state['999']?.status, 'done');

      // Release userA and ensure stale sync does not overwrite userB state.
      blocker.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(notifier.state['999']?.status, 'done');
    });
  });

  group('DoubanApi.removeInterest JSON error check', () {
    test('throws StateError when HTTP 200 payload has non-zero r', () async {
      final dio = Dio();
      dio.httpClientAdapter = _MockAdapter((_) async {
        return ResponseBody.fromString(
          jsonEncode({'r': 1, 'msg': '登录凭证已过期'}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final api = DoubanApi(dio: dio)
        ..setAuth(cookies: 'dbcl2="123:abc"; ck=9999');

      await expectLater(
        () => api.removeInterest('1292052'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('登录凭证已过期'),
          ),
        ),
      );
    });
  });

  group('TrailerPlayerPage edge cases', () {
    testWidgets('handles empty trailers list safely without RangeError',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: TrailerPlayerPage(trailers: []),
        ),
      );
      await tester.pump();
      expect(find.text('暂无可播放的预告片'), findsOneWidget);
    });

    testWidgets('rejects malformed non-HTTP trailer URL safely', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: TrailerPlayerPage(
            trailers: [
              TrailerItem(
                id: 't1',
                title: '坏链接预告',
                videoUrl: 'javascript:alert(1)',
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      expect(find.text('该预告片暂无可播放的视频地址'), findsOneWidget);
    });
  });

  group('Security & cache hygiene', () {
    test('WebDavConfig strips path traversal segments and slashes in filename',
        () {
      const cfg = WebDavConfig(
        url: 'https://dav.example.com/dav/',
        remoteDir: '../../etc/DoubanJiang/./sub',
        fileName: '../evil/backup.json',
      );
      expect(cfg.dirSegments(), ['etc', 'DoubanJiang', 'sub']);
      expect(
        cfg.buildBackupFileUrl(),
        'https://dav.example.com/dav/etc/DoubanJiang/sub/__evil_backup.json',
      );
    });

    test('PageCacheService.clearSubjectMemoryCache removes all cached entries',
        () {
      final cache = PageCacheService();
      cache.putSubjectDetail(
        '1292052',
        SubjectDetailCacheEntry(
          item: const SubjectItem(id: '1292052', title: '肖申克', type: 'movie'),
          savedAt: DateTime.now(),
        ),
      );
      expect(cache.getSubjectDetail('1292052'), isNotNull);
      cache.clearSubjectMemoryCache();
      expect(cache.getSubjectDetail('1292052'), isNull);
    });
  });
}

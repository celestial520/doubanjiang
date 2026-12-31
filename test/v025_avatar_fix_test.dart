import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:doubanjiang/models/douban_models.dart';
import 'package:doubanjiang/providers/app_providers.dart';
import 'package:doubanjiang/services/auth_storage.dart';
import 'package:doubanjiang/services/douban_api.dart';
import 'package:doubanjiang/widgets/douban_widgets.dart';

class _FakeAvatarDoubanApi extends DoubanApi {
  int fetchProfileCalls = 0;
  DoubanUser nextProfile = const DoubanUser(
    uid: '149783054',
    name: 'Aragaki Yui',
    avatar: 'https://img1.doubanio.com/icon/ul149783054-8.jpg',
    cookies: 'dbcl2="149783054:abc"; ck=1234',
    ck: '1234',
  );

  @override
  Future<DoubanUser> fetchUserProfile(
    String uid, {
    String? overrideCookies,
  }) async {
    fetchProfileCalls++;
    return nextProfile;
  }
}

void main() {
  group('DoubanApi.normalizeAvatarUrl & avatarHeaders', () {
    test('avatarHeaders uses mobile Douban Referer', () {
      expect(DoubanApi.avatarHeaders['Referer'], 'https://m.douban.com/');
      expect(DoubanApi.avatarHeaders['User-Agent'], isNotEmpty);
    });

    test('normalizes String URLs (https, http upgrade, protocol-relative)', () {
      expect(
        DoubanApi.normalizeAvatarUrl(
            'https://img1.doubanio.com/icon/u149783054-1.jpg'),
        'https://img1.doubanio.com/icon/u149783054-1.jpg',
      );
      expect(
        DoubanApi.normalizeAvatarUrl(
            'http://img1.doubanio.com/icon/u149783054-1.jpg'),
        'https://img1.doubanio.com/icon/u149783054-1.jpg',
      );
      expect(
        DoubanApi.normalizeAvatarUrl(
            '//img1.doubanio.com/icon/u149783054-1.jpg'),
        'https://img1.doubanio.com/icon/u149783054-1.jpg',
      );
    });

    test('extracts avatar URL from Map payload with priority large > normal > url',
        () {
      expect(
        DoubanApi.normalizeAvatarUrl({
          'normal': 'http://img1.doubanio.com/icon/u1-small.jpg',
          'large': 'http://img1.doubanio.com/icon/ul1-large.jpg',
        }),
        'https://img1.doubanio.com/icon/ul1-large.jpg',
      );
      expect(
        DoubanApi.normalizeAvatarUrl({
          'url': '//img2.doubanio.com/icon/u2.jpg',
        }),
        'https://img2.doubanio.com/icon/u2.jpg',
      );
    });

    test('rejects invalid non-HTTP strings and falls back to parent map keys',
        () {
      expect(DoubanApi.normalizeAvatarUrl('{normal: broken}'), '');
      expect(DoubanApi.normalizeAvatarUrl('null'), '');
      expect(DoubanApi.normalizeAvatarUrl(''), '');

      final recovered = DoubanApi.normalizeAvatarUrl(
        null,
        {
          'large_avatar': 'http://img9.doubanio.com/icon/ul149783054-9.jpg',
          'avatar': 'http://img9.doubanio.com/icon/u149783054-9.jpg',
        },
      );
      expect(recovered, 'https://img9.doubanio.com/icon/ul149783054-9.jpg');
    });
  });

  group('DoubanAvatar widget', () {
    testWidgets('shows uppercase initial when url is empty and name provided',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: DoubanAvatar(
              url: '',
              radius: 28,
              fallbackName: 'Aragaki Yui',
            ),
          ),
        ),
      );

      expect(find.text('A'), findsOneWidget);
      expect(find.byType(CachedNetworkImage), findsNothing);
    });

    testWidgets('shows person icon when both url and fallbackName are empty',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: DoubanAvatar(url: 'not-a-valid-url', radius: 16),
          ),
        ),
      );

      expect(find.byIcon(Icons.person_rounded), findsOneWidget);
      expect(find.byType(CachedNetworkImage), findsNothing);
    });

    testWidgets('renders CachedNetworkImage with avatarHeaders for valid URL',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: DoubanAvatar(
              url: 'http://img1.doubanio.com/icon/ul149783054-8.jpg',
              radius: 28,
              fallbackName: 'Aragaki Yui',
            ),
          ),
        ),
      );

      final img = tester.widget<CachedNetworkImage>(
        find.byType(CachedNetworkImage),
      );
      expect(img.imageUrl, 'https://img1.doubanio.com/icon/ul149783054-8.jpg');
      expect(img.httpHeaders, DoubanApi.avatarHeaders);
    });
  });

  group('AuthNotifier.refreshProfileIfNeeded', () {
    test('self-heals stale/empty cached avatar once per session and persists',
        () async {
      SharedPreferences.setMockInitialValues({});
      const staleUser = DoubanUser(
        uid: '149783054',
        name: 'Aragaki Yui',
        avatar: '',
        cookies: 'dbcl2="149783054:abc"; ck=1234',
        ck: '1234',
      );
      await AuthStorage.saveUser(staleUser);
      final prefs = await SharedPreferences.getInstance();

      final api = _FakeAvatarDoubanApi();
      final notifier = AuthNotifier(api, prefs: prefs);
      expect(notifier.state?.avatar, '');

      await notifier.refreshProfileIfNeeded();
      expect(api.fetchProfileCalls, 1);
      expect(
        notifier.state?.avatar,
        'https://img1.doubanio.com/icon/ul149783054-8.jpg',
      );

      final persisted = await AuthStorage.loadUser();
      expect(
        persisted?.avatar,
        'https://img1.doubanio.com/icon/ul149783054-8.jpg',
      );

      // Subsequent call in same session skips redundant network call.
      await notifier.refreshProfileIfNeeded();
      expect(api.fetchProfileCalls, 1);

      // Force refresh bypasses the once-per-session guard.
      await notifier.refreshProfileIfNeeded(force: true);
      expect(api.fetchProfileCalls, 2);
    });
  });
}

import 'package:doubanjiang/core/app_logger.dart';
import 'package:doubanjiang/core/page_transitions.dart';
import 'package:doubanjiang/core/scroll_behavior.dart';
import 'package:doubanjiang/core/ui_motion.dart';
import 'package:doubanjiang/models/douban_models.dart';
import 'package:doubanjiang/services/app_settings.dart';
import 'package:doubanjiang/services/auth_storage.dart';
import 'package:doubanjiang/services/backup_service.dart';
import 'package:doubanjiang/services/update_repository.dart';
import 'package:doubanjiang/services/webdav_service.dart';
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

  group('UpdateRepository & DownloadMirror', () {
    test('compares semantic versions correctly', () {
      expect(AppReleaseInfo.isNewerVersion('v0.2.0', '0.1.0'), isTrue);
      expect(AppReleaseInfo.isNewerVersion('v0.1.0', '0.1.0'), isFalse);
      expect(AppReleaseInfo.isNewerVersion('0.1.0', '0.2.0'), isFalse);
      expect(AppReleaseInfo.isNewerVersion('v1.0.0+5', '0.9.9'), isTrue);
    });

    test('resolves mirror URLs and migrates deprecated names', () {
      const raw =
          'https://github.com/celestial520/doubanjiang/releases/download/v0.2.0/app.apk';
      expect(DownloadMirror.direct.resolveUrl(raw), raw);
      expect(
        DownloadMirror.ghProxyEdgeOneOrg.resolveUrl(raw),
        'https://edgeone.gh-proxy.org/$raw',
      );
      expect(
        DownloadMirror.fromName('ghFast'),
        DownloadMirror.ghProxyEdgeOneOrg,
      );
      expect(
        DownloadMirror.fromName('ghFileGeeker'),
        DownloadMirror.ghProxyCdnOrg,
      );
    });

    test('picks fastest available mirror', () {
      final best = UpdateRepository.pickFastestMirror({
        DownloadMirror.direct: const MirrorProbeResult(
          mirror: DownloadMirror.direct,
          available: false,
          error: '超时',
        ),
        DownloadMirror.ghProxyEdgeOneOrg: const MirrorProbeResult(
          mirror: DownloadMirror.ghProxyEdgeOneOrg,
          available: true,
          latencyMs: 320,
        ),
        DownloadMirror.ghProxyHkOrg: const MirrorProbeResult(
          mirror: DownloadMirror.ghProxyHkOrg,
          available: true,
          latencyMs: 180,
        ),
      });
      expect(best, DownloadMirror.ghProxyHkOrg);
    });
  });

  group('WebDavConfig & AppLogger', () {
    test('normalizes WebDAV URL and builds backup file path', () {
      const cfg = WebDavConfig(
        url: 'dav.jianguoyun.com/dav///',
        remoteDir: 'DoubanJiang/Backup',
        fileName: 'doubanjiang_backup.json',
      );
      expect(cfg.normalizedBaseUrl(), 'https://dav.jianguoyun.com/dav');
      expect(
        cfg.buildBackupFileUrl(),
        'https://dav.jianguoyun.com/dav/DoubanJiang/Backup/doubanjiang_backup.json',
      );
    });

    test('sanitizes Douban cookies and auth headers in logs', () {
      const raw =
          'dbcl2="123456:secret"; ck=abcd; bid=xyz123; Authorization: Basic 123';
      final cleaned = AppLogger.sanitizeSecrets(raw);
      expect(cleaned, isNot(contains('secret')));
      expect(cleaned, isNot(contains('abcd')));
      expect(cleaned, isNot(contains('xyz123')));
      expect(cleaned, isNot(contains('Basic 123')));
    });
  });

  group('BackupService round-trip', () {
    test('encodes and parses settings, history, and optional credentials', () {
      const settings = AppSettings(
        themeMode: ThemeMode.dark,
        autoCheckUpdate: false,
        downloadMirror: DownloadMirror.ghProxyHkOrg,
        doubanApiRoute: DoubanApiRoute.custom,
        customApiBaseUrl: 'https://proxy.example.com/rexxar/api/v2',
      );
      const user = DoubanUser(
        uid: '123456',
        name: '测试豆友',
        cookies: 'dbcl2="123456:tok"; ck=Ab12',
        ck: 'Ab12',
      );

      final withCreds = BackupService.encodeBackupJson(
        settings: settings,
        searchHistory: const ['星际穿越', '漫长的季节'],
        user: user,
        includeCredentials: true,
      );
      final parsedWith = BackupService.parseBackupJson(withCreds);
      expect(parsedWith.settings?.themeMode, ThemeMode.dark);
      expect(parsedWith.settings?.autoCheckUpdate, isFalse);
      expect(parsedWith.settings?.downloadMirror, DownloadMirror.ghProxyHkOrg);
      expect(parsedWith.settings?.doubanApiRoute, DoubanApiRoute.custom);
      expect(parsedWith.searchHistory, const ['星际穿越', '漫长的季节']);
      expect(parsedWith.account?.uid, '123456');

      final noCreds = BackupService.encodeBackupJson(
        settings: settings,
        searchHistory: const ['星际穿越'],
        user: user,
        includeCredentials: false,
      );
      final parsedNo = BackupService.parseBackupJson(noCreds);
      expect(parsedNo.account, isNull);
    });
  });

  group('Motion & scroll primitives reused from nga-material', () {
    testWidgets('PressScale renders child cleanly', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          scrollBehavior: AppBouncingScrollBehavior(),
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

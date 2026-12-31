import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:doubanjiang/services/douban_api.dart';
import 'package:flutter_test/flutter_test.dart';

class _RemoveMockAdapter implements HttpClientAdapter {
  _RemoveMockAdapter(this.handler);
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
  group('DoubanApi.removeInterest endpoint & redirect handling (v0.2.8)', () {
    test('posts to /subject/<id>/remove without /j/ and accepts 302 to subject page',
        () async {
      RequestOptions? captured;
      final dio = Dio();
      dio.httpClientAdapter = _RemoveMockAdapter((opts) async {
        captured = opts;
        return ResponseBody.fromString(
          '',
          302,
          headers: {
            'location': ['https://movie.douban.com/subject/36000001/'],
          },
        );
      });
      final api = DoubanApi(dio: dio)
        ..setAuth(cookies: 'dbcl2="149783054:abc"; ck=1234', ck: '1234');

      final ok = await api.removeInterest('36000001');
      expect(ok, isTrue);
      expect(
        captured?.uri.toString(),
        'https://movie.douban.com/subject/36000001/remove',
      );
      expect(captured?.followRedirects, isFalse);
    });

    test('throws auth error when 302 redirects to accounts.douban.com login',
        () async {
      final dio = Dio();
      dio.httpClientAdapter = _RemoveMockAdapter((_) async {
        return ResponseBody.fromString(
          '',
          302,
          headers: {
            'location': ['https://accounts.douban.com/passport/login'],
          },
        );
      });
      final api = DoubanApi(dio: dio)
        ..setAuth(cookies: 'dbcl2="149783054:abc"; ck=1234');

      await expectLater(
        () => api.removeInterest('36000001'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('登录状态已失效'),
          ),
        ),
      );
    });

    test('throws security error when 302 redirects to sec.douban.com',
        () async {
      final dio = Dio();
      dio.httpClientAdapter = _RemoveMockAdapter((_) async {
        return ResponseBody.fromString(
          '',
          302,
          headers: {
            'location': ['https://sec.douban.com/c?r=https%3A%2F%2Fmovie.douban.com'],
          },
        );
      });
      final api = DoubanApi(dio: dio)
        ..setAuth(cookies: 'dbcl2="149783054:abc"; ck=1234');

      await expectLater(
        () => api.removeInterest('36000001'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('安全验证'),
          ),
        ),
      );
    });

    test('returns true when HTTP 200 JSON payload has r == 0', () async {
      final dio = Dio();
      dio.httpClientAdapter = _RemoveMockAdapter((_) async {
        return ResponseBody.fromString(
          jsonEncode({'r': 0}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final api = DoubanApi(dio: dio)
        ..setAuth(cookies: 'dbcl2="149783054:abc"; ck=1234');

      expect(await api.removeInterest('36000001'), isTrue);
    });
  });
}

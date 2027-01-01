import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import '../core/app_logger.dart';
import '../models/douban_models.dart';
import 'app_settings.dart';
import 'auth_storage.dart';

class _TimedCacheEntry<T> {
  const _TimedCacheEntry(this.value, this.savedAt);
  final T value;
  final DateTime savedAt;
}

class DoubanApi {
  DoubanApi({Dio? dio})
      : _dio = dio ?? _createDefaultDio();

  static Dio _createDefaultDio() {
    final d = Dio(
      BaseOptions(
        baseUrl: kOfficialDoubanApiBase,
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 12),
        headers: const {
          'User-Agent': mobileUserAgent,
          'Referer': 'https://m.douban.com/movie/',
          'Accept': 'application/json, text/plain, */*',
        },
      ),
    );
    d.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        client.maxConnectionsPerHost = 12;
        client.idleTimeout = const Duration(seconds: 30);
        client.autoUncompress = true;
        return client;
      },
    );
    return d;
  }

  static const String mobileUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36';

  static const Map<String, String> imageHeaders = {
    'User-Agent': mobileUserAgent,
    'Referer': 'https://movie.douban.com/',
  };

  static const Map<String, String> trailerHeaders = {
    'User-Agent': mobileUserAgent,
    'Referer': 'https://movie.douban.com/',
  };

  static const Map<String, String> avatarHeaders = {
    'User-Agent': mobileUserAgent,
    'Referer': 'https://m.douban.com/',
  };

  /// Safely extracts & normalizes a Douban avatar URL from either a String
  /// or a Map (`{large, normal, url}`), rejecting non-HTTP values and upgrading
  /// `http://` to `https://`.
  static String normalizeAvatarUrl(dynamic raw, [Map<String, dynamic>? parent]) {
    String pick(dynamic v) {
      if (v is String) {
        final s = v.trim();
        if (s.startsWith('https://')) return s;
        if (s.startsWith('http://')) return 'https://${s.substring(7)}';
        if (s.startsWith('//')) return 'https:$s';
        return '';
      }
      if (v is Map) {
        for (final k in const ['large', 'normal', 'url', 'small']) {
          final found = pick(v[k]);
          if (found.isNotEmpty) return found;
        }
      }
      return '';
    }

    final direct = pick(raw);
    if (direct.isNotEmpty) return direct;
    if (parent != null) {
      for (final k in const [
        'large_avatar',
        'avatar',
        'avatar_side_icon',
        'icon',
      ]) {
        final found = pick(parent[k]);
        if (found.isNotEmpty) return found;
      }
    }
    return '';
  }

  static const Duration _modulesCacheTtl = Duration(minutes: 3);
  static const Duration _collectionCacheTtl = Duration(seconds: 90);

  final Dio _dio;
  String _cookies = '';
  String _ck = '';

  final Map<String, _TimedCacheEntry<ModulesBundle>> _modulesCache = {};
  final Map<String, Future<ModulesBundle>> _inflightModules = {};
  final Map<String, _TimedCacheEntry<CollectionPageResult>> _collectionCache = {};
  final Map<String, Future<CollectionPageResult>> _inflightCollections = {};

  String get currentBaseUrl => _dio.options.baseUrl;

  void invalidateMemoryCache() {
    _modulesCache.clear();
    _collectionCache.clear();
  }

  void setBaseUrl(String rawBaseUrl) {
    final normalized = AppSettings.normalizeBaseUrl(rawBaseUrl);
    final target = normalized.isNotEmpty ? normalized : kOfficialDoubanApiBase;
    if (_dio.options.baseUrl != target) {
      _dio.options.baseUrl = target;
      invalidateMemoryCache();
      AppLogger.instance.info('Route', '切换豆瓣接口线路: $target');
    }
  }

  /// Probe connectivity & latency for a Douban API route (returns ms or throws).
  Future<int> probeApiRoute(String rawBaseUrl) async {
    final normalized = AppSettings.normalizeBaseUrl(rawBaseUrl);
    final base = normalized.isNotEmpty ? normalized : kOfficialDoubanApiBase;
    final sw = Stopwatch()..start();
    final res = await _dio.get<Map<String, dynamic>>(
      '$base/subject_collection/movie_showing/items',
      queryParameters: const {'start': 0, 'count': 1},
      options: Options(
        sendTimeout: const Duration(seconds: 6),
        receiveTimeout: const Duration(seconds: 6),
        headers: const {
          'User-Agent': mobileUserAgent,
          'Referer': 'https://m.douban.com/movie/',
        },
      ),
    );
    sw.stop();
    if (res.statusCode != 200 || res.data == null) {
      throw StateError('HTTP ${res.statusCode ?? 0}');
    }
    return sw.elapsedMilliseconds <= 0 ? 1 : sw.elapsedMilliseconds;
  }

  void setAuth({required String cookies, String ck = ''}) {
    final nextCookies = cookies.trim();
    if (nextCookies != _cookies) {
      invalidateMemoryCache();
    }
    _cookies = nextCookies;
    _ck = ck.trim().isNotEmpty ? ck.trim() : AuthStorage.extractCkFromCookies(_cookies);
  }

  void clearAuth() {
    if (_cookies.isNotEmpty) {
      invalidateMemoryCache();
    }
    _cookies = '';
    _ck = '';
  }

  Options _options({String? referer, bool withCookies = true}) {
    final headers = <String, dynamic>{
      'User-Agent': mobileUserAgent,
      'Referer': referer ?? 'https://m.douban.com/movie/',
    };
    if (withCookies && _cookies.isNotEmpty) {
      headers['Cookie'] = _cookies;
    }
    return Options(headers: headers);
  }

  Future<ModulesBundle> fetchMovieModules({bool forceRefresh = false}) =>
      _fetchModules('movie', forceRefresh: forceRefresh);
  Future<ModulesBundle> fetchTvModules({bool forceRefresh = false}) =>
      _fetchModules('tv', forceRefresh: forceRefresh);

  Future<ModulesBundle> _fetchModules(
    String category, {
    bool forceRefresh = false,
  }) async {
    final cacheKey = '${_dio.options.baseUrl}|$category';
    if (!forceRefresh) {
      final cached = _modulesCache[cacheKey];
      if (cached != null &&
          DateTime.now().difference(cached.savedAt) <= _modulesCacheTtl) {
        return cached.value;
      }
      final inflight = _inflightModules[cacheKey];
      if (inflight != null) return inflight;
    }

    Future<ModulesBundle> run() async {
      final res = await _dio.get<Map<String, dynamic>>(
        '/$category/modules',
        options: _options(),
      );
      final modules = (res.data?['modules'] as List?) ?? const [];
      final ranks = <RankBoard>[];
      final charts = <RankBoard>[];

      for (final m in modules.whereType<Map<String, dynamic>>()) {
        final key = m['key']?.toString() ?? '';
        final data = m['data'];
        if (data is! Map<String, dynamic>) continue;
        if (key == 'selected_collections') {
          final cols = (data['selected_collections'] as List?) ?? const [];
          for (final c in cols.whereType<Map<String, dynamic>>()) {
            final board = RankBoard.fromSelectedCollection(c);
            if (board.id.isNotEmpty && board.title.isNotEmpty) {
              ranks.add(board);
            }
          }
        } else if (key == 'selected_chart_collections') {
          final cols = (data['selected_collections'] as List?) ?? const [];
          for (final c in cols.whereType<Map<String, dynamic>>()) {
            final board = RankBoard.fromChartCollection(c);
            if (board.id.isNotEmpty && board.title.isNotEmpty) {
              charts.add(board);
            }
          }
        }
      }
      final bundle = ModulesBundle(rankBoards: ranks, chartBoards: charts);
      if (ranks.isNotEmpty || charts.isNotEmpty) {
        _modulesCache[cacheKey] = _TimedCacheEntry(bundle, DateTime.now());
      }
      return bundle;
    }

    final future = run();
    _inflightModules[cacheKey] = future;
    try {
      return await future;
    } finally {
      if (identical(_inflightModules[cacheKey], future)) {
        _inflightModules.remove(cacheKey);
      }
    }
  }

  Future<CollectionPageResult> fetchCollection(
    String collectionId, {
    int start = 0,
    int count = 18,
    bool forceRefresh = false,
  }) async {
    final cacheKey = '${_dio.options.baseUrl}|$collectionId|$start|$count';
    final cacheable = start == 0;
    if (cacheable && !forceRefresh) {
      final cached = _collectionCache[cacheKey];
      if (cached != null &&
          DateTime.now().difference(cached.savedAt) <= _collectionCacheTtl) {
        return cached.value;
      }
      final inflight = _inflightCollections[cacheKey];
      if (inflight != null) return inflight;
    }

    Future<CollectionPageResult> run() async {
      final res = await _dio.get<Map<String, dynamic>>(
        '/subject_collection/$collectionId/items',
        queryParameters: {'start': start, 'count': count},
        options: _options(
          referer: 'https://m.douban.com/subject_collection/$collectionId/',
        ),
      );
      final data = res.data ?? const <String, dynamic>{};
      final rawItems = (data['subject_collection_items'] as List?) ?? const [];
      final items = rawItems
          .whereType<Map<String, dynamic>>()
          .map(SubjectItem.fromJson)
          .where((s) => s.id.isNotEmpty)
          .toList();
      final result = CollectionPageResult(
        items: items,
        total: (data['total'] as num?)?.toInt() ?? items.length,
      );
      if (cacheable && items.isNotEmpty) {
        _collectionCache[cacheKey] = _TimedCacheEntry(result, DateTime.now());
        if (_collectionCache.length > 32) {
          _collectionCache.remove(_collectionCache.keys.first);
        }
      }
      return result;
    }

    final future = run();
    if (cacheable) {
      _inflightCollections[cacheKey] = future;
    }
    try {
      return await future;
    } finally {
      if (cacheable && identical(_inflightCollections[cacheKey], future)) {
        _inflightCollections.remove(cacheKey);
      }
    }
  }

  Future<RankBoard?> fetchCollectionMeta(String collectionId) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/subject_collection/$collectionId',
        options: _options(),
      );
      if (res.data == null) return null;
      return RankBoard.fromSelectedCollection(res.data!);
    } catch (_) {
      return null;
    }
  }

  Future<SubjectItem> fetchSubjectDetail(String type, String id) async {
    final primary = (type == 'tv') ? 'tv' : 'movie';
    final fallback = (primary == 'tv') ? 'movie' : 'tv';
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/$primary/$id',
        options: _options(),
      );
      if (res.data != null) return SubjectItem.fromJson(res.data!);
    } on DioException catch (e) {
      final code = e.response?.statusCode ?? 0;
      if (code != 301 && code != 302 && code != 404) rethrow;
    }
    final res = await _dio.get<Map<String, dynamic>>(
      '/$fallback/$id',
      options: _options(),
    );
    return SubjectItem.fromJson(res.data ?? const <String, dynamic>{});
  }

  Future<RatingDetail> fetchSubjectRating(String type, String id) async {
    final t = (type == 'tv') ? 'tv' : 'movie';
    final res = await _dio.get<Map<String, dynamic>>(
      '/$t/$id/rating',
      options: _options(),
    );
    return RatingDetail.fromJson(res.data ?? const <String, dynamic>{});
  }

  Future<List<CreditItem>> fetchSubjectCredits(String type, String id) async {
    final t = (type == 'tv') ? 'tv' : 'movie';
    final res = await _dio.get<Map<String, dynamic>>(
      '/$t/$id/credits',
      options: _options(),
    );
    final raw = (res.data?['items'] as List?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(CreditItem.fromJson)
        .where((c) => c.name.isNotEmpty)
        .toList();
  }

  Future<List<PhotoItem>> fetchSubjectPhotos(
    String type,
    String id, {
    int start = 0,
    int count = 12,
  }) async {
    final t = (type == 'tv') ? 'tv' : 'movie';
    final res = await _dio.get<Map<String, dynamic>>(
      '/$t/$id/photos',
      queryParameters: {'start': start, 'count': count},
      options: _options(),
    );
    final raw = (res.data?['photos'] as List?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(PhotoItem.fromJson)
        .where((p) => p.normalUrl.isNotEmpty)
        .toList();
  }

  Future<List<TrailerItem>> fetchSubjectTrailers(String type, String id) async {
    final t = (type == 'tv') ? 'tv' : 'movie';
    final res = await _dio.get<Map<String, dynamic>>(
      '/$t/$id/trailers',
      options: _options(),
    );
    final raw = (res.data?['trailers'] as List?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(TrailerItem.fromJson)
        .where((tr) => tr.videoUrl.isNotEmpty || tr.coverUrl.isNotEmpty)
        .toList();
  }

  Future<(List<ShortComment>, int)> fetchSubjectInterests(
    String type,
    String id, {
    int start = 0,
    int count = 20,
    String orderBy = 'hot',
  }) async {
    final t = (type == 'tv') ? 'tv' : 'movie';
    final candidates = orderBy == 'latest' ? const ['latest', 'time'] : [orderBy];
    Object? lastErr;
    for (final order in candidates) {
      try {
        final res = await _dio.get<Map<String, dynamic>>(
          '/$t/$id/interests',
          queryParameters: {
            'start': start,
            'count': count,
            'order_by': order,
            'status': 'done',
            'following': 0,
            'for_mobile': 1,
          },
          options: _options(referer: 'https://m.douban.com/$t/subject/$id/'),
        );
        final raw = (res.data?['interests'] as List?) ?? const [];
        final total = (res.data?['total'] as num?)?.toInt() ?? raw.length;
        final list = raw
            .whereType<Map<String, dynamic>>()
            .map(ShortComment.fromJson)
            .where((c) => c.comment.isNotEmpty)
            .toList();
        return (list, total);
      } catch (e) {
        lastErr = e;
        if (order == candidates.last) rethrow;
      }
    }
    throw lastErr ?? StateError('加载短评失败');
  }

  Future<(List<ReviewItem>, int)> fetchSubjectReviews(
    String type,
    String id, {
    int start = 0,
    int count = 10,
  }) async {
    final t = (type == 'tv') ? 'tv' : 'movie';
    final res = await _dio.get<Map<String, dynamic>>(
      '/$t/$id/reviews',
      queryParameters: {'start': start, 'count': count},
      options: _options(),
    );
    final raw = (res.data?['reviews'] as List?) ?? const [];
    final total = (res.data?['total'] as num?)?.toInt() ?? raw.length;
    final list = raw
        .whereType<Map<String, dynamic>>()
        .map(ReviewItem.fromJson)
        .where((r) => r.title.isNotEmpty)
        .toList();
    return (list, total);
  }

  Future<ReviewItem> fetchReviewDetail(String reviewId) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/review/$reviewId',
      options: _options(),
    );
    return ReviewItem.fromJson(res.data ?? const <String, dynamic>{});
  }

  Future<List<SubjectItem>> fetchRecommendations(
    String type,
    String id, {
    int count = 12,
  }) async {
    final t = (type == 'tv') ? 'tv' : 'movie';
    final res = await _dio.get<List<dynamic>>(
      '/$t/$id/recommendations',
      queryParameters: {'count': count},
      options: _options(),
    );
    final raw = res.data ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(SubjectItem.fromJson)
        .where((s) => s.id.isNotEmpty)
        .toList();
  }

  /// Note: Douban's `/search/subjects?type=movie` returns BOTH movie and tv items
  /// (`type=tv` returns HTTP 500 on Douban's mobile endpoint).
  Future<(List<SubjectItem>, int)> searchSubjects(
    String query, {
    int start = 0,
    int count = 20,
  }) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/search/subjects',
      queryParameters: {
        'type': 'movie',
        'q': query.trim(),
        'start': start,
        'count': count,
      },
      options: _options(referer: 'https://m.douban.com/search/'),
    );
    final subjectsMap = res.data?['subjects'];
    if (subjectsMap is! Map<String, dynamic>) return (<SubjectItem>[], 0);
    final raw = (subjectsMap['items'] as List?) ?? const [];
    final total = (subjectsMap['total'] as num?)?.toInt() ?? raw.length;
    final items = raw
        .whereType<Map<String, dynamic>>()
        .where((e) => e['layout'] == 'subject')
        .map(SubjectItem.fromJson)
        .where((s) => s.id.isNotEmpty && (s.type == 'movie' || s.type == 'tv'))
        .toList();
    return (items, total);
  }

  Future<DoubanUser> fetchUserProfile(String uid, {String? overrideCookies}) async {
    final opts = overrideCookies != null
        ? Options(headers: {
            'User-Agent': mobileUserAgent,
            'Referer': 'https://m.douban.com/mine/',
            'Cookie': overrideCookies,
          })
        : _options(referer: 'https://m.douban.com/mine/');
    final res = await _dio.get<Map<String, dynamic>>(
      '/user/$uid',
      options: opts,
    );
    final d = res.data ?? const <String, dynamic>{};
    final loc = d['loc'];
    final locName = loc is Map ? (loc['name']?.toString() ?? '') : '';
    final cookies = overrideCookies ?? _cookies;
    final rawName = d['name']?.toString().trim() ?? '';
    return DoubanUser(
      uid: d['id']?.toString().trim().isNotEmpty == true
          ? d['id'].toString().trim()
          : uid,
      name: rawName.isNotEmpty ? rawName : '豆友$uid',
      avatar: normalizeAvatarUrl(d['large_avatar'] ?? d['avatar'], d),
      intro: d['intro']?.toString() ?? '',
      locName: locName,
      cookies: cookies,
      ck: AuthStorage.extractCkFromCookies(cookies),
    );
  }

  Future<(List<UserInterest>, int)> fetchUserInterests(
    String uid, {
    required String type, // 'movie' | 'tv'
    required String status, // 'wish' | 'doing' | 'done'
    int start = 0,
    int count = 20,
  }) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/user/$uid/interests',
      queryParameters: {
        'type': type,
        'status': status,
        'start': start,
        'count': count,
      },
      options: _options(referer: 'https://m.douban.com/mine/'),
    );
    final data = res.data ?? const <String, dynamic>{};
    final raw = (data['interests'] as List?) ?? const [];
    final total = (data['total'] as num?)?.toInt() ?? raw.length;
    final list = raw
        .whereType<Map<String, dynamic>>()
        .map(UserInterest.fromJson)
        .toList();
    return (list, total);
  }

  Future<bool> submitInterest({
    required String subjectId,
    required String status, // 'wish' | 'doing' | 'done'
    int rating = 0,
    String comment = '',
    String tags = '',
  }) async {
    if (_cookies.isEmpty) {
      throw StateError('请先登录豆瓣账号');
    }
    final interest = switch (status) {
      'wish' => 'wish',
      'doing' => 'do',
      _ => 'collect',
    };
    final ckVal = _ck.isNotEmpty ? _ck : AuthStorage.extractCkFromCookies(_cookies);
    final form = <String, dynamic>{
      'ck': ckVal,
      'interest': interest,
      'rating': (status != 'wish' && rating >= 1 && rating <= 5) ? '$rating' : '',
      'foldcollect': 'U',
      'tags': tags.trim(),
      'comment': comment.trim(),
    };
    final res = await _dio.post<dynamic>(
      'https://movie.douban.com/j/subject/$subjectId/interest',
      data: form,
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        headers: {
          'User-Agent': mobileUserAgent,
          'Cookie': _cookies,
          'Origin': 'https://movie.douban.com',
          'Referer': 'https://movie.douban.com/subject/$subjectId/',
          'X-Requested-With': 'XMLHttpRequest',
        },
        validateStatus: (s) => s != null && s < 500,
      ),
    );
    if (res.statusCode == 200) {
      final data = res.data;
      if (data is Map && data['r'] == 0) return true;
      if (data is Map && data['msg'] != null) {
        throw StateError(data['msg'].toString());
      }
      return true;
    }
    throw StateError('评分提交失败（HTTP ${res.statusCode}），请重新登录后重试');
  }

  Future<bool> removeInterest(String subjectId) async {
    if (_cookies.isEmpty) {
      throw StateError('请先登录豆瓣账号');
    }
    final ckVal = _ck.isNotEmpty ? _ck : AuthStorage.extractCkFromCookies(_cookies);
    final res = await _dio.post<dynamic>(
      'https://movie.douban.com/subject/$subjectId/remove',
      data: {'ck': ckVal},
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        followRedirects: false,
        headers: {
          'User-Agent': mobileUserAgent,
          'Cookie': _cookies,
          'Origin': 'https://movie.douban.com',
          'Referer': 'https://movie.douban.com/subject/$subjectId/',
          'X-Requested-With': 'XMLHttpRequest',
        },
        validateStatus: (s) => s != null && s < 500,
      ),
    );
    final code = res.statusCode ?? 0;
    if (code == 301 || code == 302 || code == 303) {
      final location = (res.headers.value('location') ?? '').toLowerCase();
      if (location.contains('accounts.douban.com') || location.contains('/login')) {
        throw StateError('登录状态已失效，请重新登录后重试');
      }
      if (location.contains('sec.douban.com')) {
        throw StateError('触发豆瓣安全验证，请稍后重试或重新登录');
      }
      return true;
    }
    if (code == 200) {
      final data = res.data;
      if (data is Map) {
        final r = data['r'];
        if (r == null || r == 0 || r == false) return true;
        final msg = data['msg']?.toString().trim() ?? '';
        throw StateError(msg.isNotEmpty ? msg : '取消标记失败，请重新登录后重试');
      }
      if (data is String && data.contains('accounts.douban.com/passport/login')) {
        throw StateError('登录状态已失效，请重新登录后重试');
      }
      return true;
    }
    throw StateError('取消标记失败（HTTP $code），请重新登录后重试');
  }


  Future<({int voteCount, bool isVoted})> voteShortComment({
    required String subjectId,
    required String commentId,
    required int currentVoteCount,
    bool currentlyVoted = false,
    String subjectType = 'movie',
  }) async {
    if (_cookies.isEmpty) {
      throw StateError('请先登录豆瓣账号');
    }
    if (commentId.trim().isEmpty) {
      throw StateError('无效的评论 ID');
    }
    final ckVal = _ck.isNotEmpty ? _ck : AuthStorage.extractCkFromCookies(_cookies);
    if (currentlyVoted) {
      return _unvoteShortComment(
        subjectId: subjectId,
        commentId: commentId,
        currentVoteCount: currentVoteCount,
        ckVal: ckVal,
        subjectType: subjectType,
      );
    }
    final res = await _dio.post<dynamic>(
      'https://movie.douban.com/j/comment/vote',
      data: {'id': commentId, 'ck': ckVal},
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        followRedirects: false,
        headers: {
          'User-Agent': mobileUserAgent,
          'Cookie': _cookies,
          'Origin': 'https://movie.douban.com',
          'Referer': 'https://movie.douban.com/subject/$subjectId/comments',
          'X-Requested-With': 'XMLHttpRequest',
        },
        validateStatus: (s) => s != null && s < 500,
      ),
    );
    final code = res.statusCode ?? 0;
    if (code == 301 || code == 302 || code == 303) {
      final location = (res.headers.value('location') ?? '').toLowerCase();
      if (location.contains('accounts.douban.com') || location.contains('/login')) {
        throw StateError('登录状态已失效，请重新登录后重试');
      }
      if (location.contains('sec.douban.com')) {
        throw StateError('触发豆瓣安全验证，请稍后重试');
      }
    }
    if (code == 200) {
      final data = res.data;
      if (data is Map) {
        final r = data['r'];
        if (r != null && r != 0 && r != false) {
          final msg = data['msg']?.toString().trim() ?? '';
          throw StateError(msg.isNotEmpty ? msg : '点赞失败，请稍后重试');
        }
        final rawCount = data['count'] ?? data['value'] ?? data['vote_count'];
        final parsedCount = rawCount is num
            ? rawCount.toInt()
            : int.tryParse(rawCount?.toString() ?? '');
        final bool? explicitVoted = data['is_voted'] is bool
            ? data['is_voted'] as bool
            : (data['voted'] is bool ? data['voted'] as bool : null);
        final nextVoted = explicitVoted ?? true;
        final nextCount = parsedCount ?? (currentVoteCount + 1);
        return (voteCount: nextCount, isVoted: nextVoted);
      }
      return (voteCount: currentVoteCount + 1, isVoted: true);
    }
    throw StateError('点赞失败（HTTP $code），请重新登录后重试');
  }

  Future<({int voteCount, bool isVoted})> _unvoteShortComment({
    required String subjectId,
    required String commentId,
    required int currentVoteCount,
    required String ckVal,
    required String subjectType,
  }) async {
    final t = subjectType == 'tv' ? 'tv' : 'movie';
    final candidates = <(String url, String origin, String referer, Map<String, dynamic> body)>[
      (
        '/$t/$subjectId/interest/$commentId/unvote',
        'https://m.douban.com',
        'https://m.douban.com/movie/subject/$subjectId/comments',
        {'ck': ckVal},
      ),
      (
        '/interest/$commentId/unvote',
        'https://m.douban.com',
        'https://m.douban.com/movie/subject/$subjectId/comments',
        {'ck': ckVal},
      ),
      (
        'https://movie.douban.com/j/comment/unvote',
        'https://movie.douban.com',
        'https://movie.douban.com/subject/$subjectId/comments',
        {'id': commentId, 'ck': ckVal},
      ),
    ];

    for (final (url, origin, referer, body) in candidates) {
      try {
        final res = await _dio.post<dynamic>(
          url,
          data: body,
          options: Options(
            contentType: Headers.formUrlEncodedContentType,
            followRedirects: false,
            headers: {
              'User-Agent': mobileUserAgent,
              'Cookie': _cookies,
              'Origin': origin,
              'Referer': referer,
              'X-Requested-With': 'XMLHttpRequest',
            },
            validateStatus: (s) => s != null && s < 500,
          ),
        );
        final code = res.statusCode ?? 0;
        if (code == 301 || code == 302 || code == 303) {
          final location = (res.headers.value('location') ?? '').toLowerCase();
          if (location.contains('accounts.douban.com') || location.contains('/login')) {
            throw StateError('登录状态已失效，请重新登录后重试');
          }
          if (location.contains('sec.douban.com')) {
            throw StateError('触发豆瓣安全验证，请稍后重试');
          }
          continue;
        }
        if (code == 200) {
          final data = res.data;
          if (data is Map) {
            final r = data['r'];
            if (r != null && r != 0 && r != false) {
              continue;
            }
            if (data['code'] is num && (data['code'] as num) != 0) {
              continue;
            }
            final rawCount = data['count'] ?? data['value'] ?? data['vote_count'];
            final parsedCount = rawCount is num
                ? rawCount.toInt()
                : int.tryParse(rawCount?.toString() ?? '');
            final bool? explicitVoted = data['is_voted'] is bool
                ? data['is_voted'] as bool
                : (data['voted'] is bool ? data['voted'] as bool : null);
            if (explicitVoted == true) {
              continue;
            }
            if (parsedCount != null && parsedCount >= currentVoteCount && explicitVoted == null) {
              continue;
            }
            final nextCount = parsedCount ??
                (currentVoteCount > 0 ? currentVoteCount - 1 : 0);
            return (voteCount: nextCount, isVoted: false);
          }
        }
      } on StateError {
        rethrow;
      } catch (_) {
        // Try next candidate endpoint.
      }
    }
    throw StateError('豆瓣网页接口暂不支持取消短评点赞');
  }

  Future<CelebrityDetail> fetchCelebrityDetail(String id) async {
    for (final path in ['/celebrity/$id', '/personage/$id']) {
      try {
        final res = await _dio.get<Map<String, dynamic>>(
          path,
          options: _options(referer: 'https://m.douban.com/movie/celebrity/$id/'),
        );
        if (res.data != null && (res.data!['name'] != null || res.data!['title'] != null)) {
          return CelebrityDetail.fromJson(res.data!);
        }
      } on DioException catch (e) {
        final code = e.response?.statusCode ?? 0;
        if (code != 301 && code != 302 && code != 404) rethrow;
      }
    }
    throw StateError('无法获取影人详情');
  }

  Future<(List<CelebrityWork>, int)> fetchCelebrityWorks(
    String id, {
    int start = 0,
    int count = 20,
    String sortBy = 'vote', // 'vote' | 'time'
    String? fallbackName,
  }) async {
    if (id.isNotEmpty) {
      for (final path in ['/celebrity/$id/works', '/personage/$id/works']) {
        try {
          final res = await _dio.get<Map<String, dynamic>>(
            path,
            queryParameters: {
              'start': start,
              'count': count,
              'sortby': sortBy,
            },
            options: _options(referer: 'https://m.douban.com/movie/celebrity/$id/'),
          );
          final data = res.data ?? const <String, dynamic>{};
          final raw = (data['works'] as List?) ??
              (data['items'] as List?) ??
              const [];
          final total = (data['total'] as num?)?.toInt() ?? raw.length;
          final works = raw
              .whereType<Map<String, dynamic>>()
              .map(CelebrityWork.fromJson)
              .where((w) => w.subject.id.isNotEmpty)
              .toList();
          if (works.isNotEmpty || total == 0) {
            return (works, total);
          }
        } on DioException catch (e) {
          final code = e.response?.statusCode ?? 0;
          if (code != 301 && code != 302 && code != 404) rethrow;
        }
      }
    }

    // Fallback: search by celebrity name so tapping any cast member still shows films.
    final name = fallbackName?.trim() ?? '';
    if (name.isNotEmpty) {
      final (items, total) = await searchSubjects(name, start: start, count: count);
      return (items.map((s) => CelebrityWork(subject: s)).toList(), total);
    }
    return (const <CelebrityWork>[], 0);
  }

  Future<GithubReleaseInfo?> checkLatestGithubRelease() async {
    final res = await _dio.get<Map<String, dynamic>>(
      'https://api.github.com/repos/celestial520/doubanjiang/releases/latest',
      options: Options(
        headers: const {'Accept': 'application/vnd.github+json'},
        sendTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10),
      ),
    );
    final d = res.data;
    if (d == null) return null;
    final tag = d['tag_name']?.toString() ?? '';
    if (tag.isEmpty) return null;
    return GithubReleaseInfo(
      tagName: tag,
      htmlUrl: d['html_url']?.toString() ??
          'https://github.com/celestial520/doubanjiang/releases',
      body: d['body']?.toString() ?? '',
    );
  }
}

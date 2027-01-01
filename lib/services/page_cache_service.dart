import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/douban_models.dart';

class MovieHomeSnapshot {
  const MovieHomeSnapshot({
    this.showing = const [],
    this.showingTotal = 0,
    this.hot = const [],
    this.hotTotal = 0,
    this.soon = const [],
    this.soonTotal = 0,
    this.rankBoards = const [],
    this.chartBoards = const [],
  });

  final List<SubjectItem> showing;
  final int showingTotal;
  final List<SubjectItem> hot;
  final int hotTotal;
  final List<SubjectItem> soon;
  final int soonTotal;
  final List<RankBoard> rankBoards;
  final List<RankBoard> chartBoards;

  bool get hasAnyData =>
      showing.isNotEmpty ||
      hot.isNotEmpty ||
      soon.isNotEmpty ||
      rankBoards.isNotEmpty ||
      chartBoards.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'showing': showing.map((e) => e.toJson()).toList(),
        'showingTotal': showingTotal,
        'hot': hot.map((e) => e.toJson()).toList(),
        'hotTotal': hotTotal,
        'soon': soon.map((e) => e.toJson()).toList(),
        'soonTotal': soonTotal,
        'rankBoards': rankBoards.map((e) => e.toJson()).toList(),
        'chartBoards': chartBoards.map((e) => e.toJson()).toList(),
      };

  factory MovieHomeSnapshot.fromJson(Map<String, dynamic> json) {
    return MovieHomeSnapshot(
      showing: _decodeSubjects(json['showing']),
      showingTotal: (json['showingTotal'] as num?)?.toInt() ?? 0,
      hot: _decodeSubjects(json['hot']),
      hotTotal: (json['hotTotal'] as num?)?.toInt() ?? 0,
      soon: _decodeSubjects(json['soon']),
      soonTotal: (json['soonTotal'] as num?)?.toInt() ?? 0,
      rankBoards: _decodeBoards(json['rankBoards']),
      chartBoards: _decodeBoards(json['chartBoards']),
    );
  }
}

class TvHomeSnapshot {
  const TvHomeSnapshot({
    this.tvHot = const [],
    this.tvHotTotal = 0,
    this.variety = const [],
    this.varietyTotal = 0,
    this.rankBoards = const [],
    this.chartBoards = const [],
  });

  final List<SubjectItem> tvHot;
  final int tvHotTotal;
  final List<SubjectItem> variety;
  final int varietyTotal;
  final List<RankBoard> rankBoards;
  final List<RankBoard> chartBoards;

  bool get hasAnyData =>
      tvHot.isNotEmpty ||
      variety.isNotEmpty ||
      rankBoards.isNotEmpty ||
      chartBoards.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'tvHot': tvHot.map((e) => e.toJson()).toList(),
        'tvHotTotal': tvHotTotal,
        'variety': variety.map((e) => e.toJson()).toList(),
        'varietyTotal': varietyTotal,
        'rankBoards': rankBoards.map((e) => e.toJson()).toList(),
        'chartBoards': chartBoards.map((e) => e.toJson()).toList(),
      };

  factory TvHomeSnapshot.fromJson(Map<String, dynamic> json) {
    return TvHomeSnapshot(
      tvHot: _decodeSubjects(json['tvHot']),
      tvHotTotal: (json['tvHotTotal'] as num?)?.toInt() ?? 0,
      variety: _decodeSubjects(json['variety']),
      varietyTotal: (json['varietyTotal'] as num?)?.toInt() ?? 0,
      rankBoards: _decodeBoards(json['rankBoards']),
      chartBoards: _decodeBoards(json['chartBoards']),
    );
  }
}

class RankHomeSnapshot {
  const RankHomeSnapshot({
    this.movieRanks = const [],
    this.movieCharts = const [],
    this.tvRanks = const [],
    this.tvCharts = const [],
  });

  final List<RankBoard> movieRanks;
  final List<RankBoard> movieCharts;
  final List<RankBoard> tvRanks;
  final List<RankBoard> tvCharts;

  bool get hasAnyData =>
      movieRanks.isNotEmpty ||
      movieCharts.isNotEmpty ||
      tvRanks.isNotEmpty ||
      tvCharts.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'movieRanks': movieRanks.map((e) => e.toJson()).toList(),
        'movieCharts': movieCharts.map((e) => e.toJson()).toList(),
        'tvRanks': tvRanks.map((e) => e.toJson()).toList(),
        'tvCharts': tvCharts.map((e) => e.toJson()).toList(),
      };

  factory RankHomeSnapshot.fromJson(Map<String, dynamic> json) {
    return RankHomeSnapshot(
      movieRanks: _decodeBoards(json['movieRanks']),
      movieCharts: _decodeBoards(json['movieCharts']),
      tvRanks: _decodeBoards(json['tvRanks']),
      tvCharts: _decodeBoards(json['tvCharts']),
    );
  }
}

class SubjectDetailCacheEntry {
  const SubjectDetailCacheEntry({
    required this.item,
    required this.savedAt,
    this.rating,
    this.credits = const [],
    this.photos = const [],
    this.trailers = const [],
    this.comments = const [],
    this.commentsTotal = 0,
    this.reviews = const [],
    this.reviewsTotal = 0,
    this.recommendations = const [],
  });

  final SubjectItem item;
  final DateTime savedAt;
  final RatingDetail? rating;
  final List<CreditItem> credits;
  final List<PhotoItem> photos;
  final List<TrailerItem> trailers;
  final List<ShortComment> comments;
  final int commentsTotal;
  final List<ReviewItem> reviews;
  final int reviewsTotal;
  final List<SubjectItem> recommendations;
}

class CollectionCacheEntry {
  const CollectionCacheEntry({
    required this.items,
    required this.total,
    required this.savedAt,
  });

  final List<SubjectItem> items;
  final int total;
  final DateTime savedAt;
}

class ProfileInterestsCacheEntry {
  const ProfileInterestsCacheEntry({
    required this.items,
    required this.total,
    required this.savedAt,
  });

  final List<UserInterest> items;
  final int total;
  final DateTime savedAt;

  Map<String, dynamic> toJson() => {
        'items': items.map((e) => e.toCacheJsonWithSubject()).toList(),
        'total': total,
        'savedAt': savedAt.millisecondsSinceEpoch,
      };

  factory ProfileInterestsCacheEntry.fromJson(Map<String, dynamic> json) {
    final raw = json['items'];
    final list = raw is List
        ? raw
            .whereType<Map>()
            .map((e) => UserInterest.fromJson(Map<String, dynamic>.from(e)))
            .where((i) => i.subject != null && i.subject!.id.isNotEmpty)
            .toList()
        : const <UserInterest>[];
    final ms = (json['savedAt'] as num?)?.toInt();
    return ProfileInterestsCacheEntry(
      items: list,
      total: (json['total'] as num?)?.toInt() ?? list.length,
      savedAt: ms != null
          ? DateTime.fromMillisecondsSinceEpoch(ms)
          : DateTime.now(),
    );
  }
}

/// Stale-while-revalidate disk + memory cache for fast cold start & page opens.
class PageCacheService {
  PageCacheService([this._prefs]);

  static const _kMovieHome = 'douban_cache_movie_home_v1';
  static const _kTvHomePrefix = 'douban_cache_tv_home_v1_';
  static const _kRankHome = 'douban_cache_rank_home_v1';
  static const _kProfileInterestsPrefix = 'douban_cache_profile_interests_v1_';
  static const int _maxSubjectCacheEntries = 50;
  static const Duration _subjectCacheTtl = Duration(minutes: 15);
  static const int _maxCollectionCacheEntries = 24;
  static const Duration _collectionCacheTtl = Duration(minutes: 10);
  static const int _maxProfileInterestsEntries = 12;
  static const Duration _profileInterestsCacheTtl = Duration(minutes: 10);

  SharedPreferences? _prefs;
  final Map<String, SubjectDetailCacheEntry> _subjectMemoryCache = {};
  final Map<String, CollectionCacheEntry> _collectionMemoryCache = {};
  final Map<String, ProfileInterestsCacheEntry> _profileInterestsCache = {};

  Future<SharedPreferences> _getPrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  MovieHomeSnapshot? loadMovieHomeSync() {
    final raw = _prefs?.getString(_kMovieHome);
    return _parseMovieHome(raw);
  }

  Future<MovieHomeSnapshot?> loadMovieHome() async {
    final prefs = await _getPrefs();
    return _parseMovieHome(prefs.getString(_kMovieHome));
  }

  Future<void> saveMovieHome(MovieHomeSnapshot snapshot) async {
    if (!snapshot.hasAnyData) return;
    final prefs = await _getPrefs();
    await prefs.setString(_kMovieHome, jsonEncode(snapshot.toJson()));
  }

  TvHomeSnapshot? loadTvHomeSync(String categoryId) {
    final raw = _prefs?.getString('$_kTvHomePrefix$categoryId');
    return _parseTvHome(raw);
  }

  Future<TvHomeSnapshot?> loadTvHome(String categoryId) async {
    final prefs = await _getPrefs();
    return _parseTvHome(prefs.getString('$_kTvHomePrefix$categoryId'));
  }

  Future<void> saveTvHome(String categoryId, TvHomeSnapshot snapshot) async {
    if (!snapshot.hasAnyData) return;
    final prefs = await _getPrefs();
    await prefs.setString(
      '$_kTvHomePrefix$categoryId',
      jsonEncode(snapshot.toJson()),
    );
  }

  RankHomeSnapshot? loadRankHomeSync() {
    final raw = _prefs?.getString(_kRankHome);
    return _parseRankHome(raw);
  }

  Future<RankHomeSnapshot?> loadRankHome() async {
    final prefs = await _getPrefs();
    return _parseRankHome(prefs.getString(_kRankHome));
  }

  Future<void> saveRankHome(RankHomeSnapshot snapshot) async {
    if (!snapshot.hasAnyData) return;
    final prefs = await _getPrefs();
    await prefs.setString(_kRankHome, jsonEncode(snapshot.toJson()));
  }

  SubjectDetailCacheEntry? getSubjectDetail(String subjectId) {
    final entry = _subjectMemoryCache[subjectId];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.savedAt) > _subjectCacheTtl) {
      _subjectMemoryCache.remove(subjectId);
      return null;
    }
    return entry;
  }

  void putSubjectDetail(String subjectId, SubjectDetailCacheEntry entry) {
    if (subjectId.isEmpty) return;
    _subjectMemoryCache.remove(subjectId);
    _subjectMemoryCache[subjectId] = entry;
    while (_subjectMemoryCache.length > _maxSubjectCacheEntries) {
      _subjectMemoryCache.remove(_subjectMemoryCache.keys.first);
    }
  }

  void invalidateSubjectDetail(String subjectId) {
    _subjectMemoryCache.remove(subjectId);
  }

  void clearSubjectMemoryCache() {
    _subjectMemoryCache.clear();
  }

  CollectionCacheEntry? getCollection(String collectionId) {
    final entry = _collectionMemoryCache[collectionId];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.savedAt) > _collectionCacheTtl) {
      _collectionMemoryCache.remove(collectionId);
      return null;
    }
    return entry;
  }

  void putCollection(String collectionId, CollectionCacheEntry entry) {
    if (collectionId.isEmpty || entry.items.isEmpty) return;
    _collectionMemoryCache.remove(collectionId);
    _collectionMemoryCache[collectionId] = entry;
    while (_collectionMemoryCache.length > _maxCollectionCacheEntries) {
      _collectionMemoryCache.remove(_collectionMemoryCache.keys.first);
    }
  }

  void invalidateCollection(String collectionId) {
    _collectionMemoryCache.remove(collectionId);
  }

  ProfileInterestsCacheEntry? getProfileInterests(String key) {
    final entry = _profileInterestsCache[key];
    if (entry != null) {
      if (DateTime.now().difference(entry.savedAt) <= _profileInterestsCacheTtl) {
        return entry;
      }
      _profileInterestsCache.remove(key);
    }
    return loadProfileInterestsSync(key);
  }

  ProfileInterestsCacheEntry? loadProfileInterestsSync(String key) {
    if (key.isEmpty) return null;
    final raw = _prefs?.getString('$_kProfileInterestsPrefix$key');
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      if (map is Map<String, dynamic>) {
        final entry = ProfileInterestsCacheEntry.fromJson(map);
        if (entry.items.isNotEmpty) {
          _profileInterestsCache[key] = entry;
          return entry;
        }
      }
    } catch (_) {}
    return null;
  }

  void putProfileInterests(String key, ProfileInterestsCacheEntry entry) {
    if (key.isEmpty) return;
    _profileInterestsCache.remove(key);
    _profileInterestsCache[key] = entry;
    while (_profileInterestsCache.length > _maxProfileInterestsEntries) {
      _profileInterestsCache.remove(_profileInterestsCache.keys.first);
    }
  }

  Future<void> saveProfileInterests(
    String key,
    ProfileInterestsCacheEntry entry,
  ) async {
    putProfileInterests(key, entry);
    if (key.isEmpty || entry.items.isEmpty) return;
    try {
      final prefs = await _getPrefs();
      await prefs.setString(
        '$_kProfileInterestsPrefix$key',
        jsonEncode(entry.toJson()),
      );
    } catch (_) {}
  }

  void clearProfileInterests() {
    _profileInterestsCache.clear();
  }

  static MovieHomeSnapshot? _parseMovieHome(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      if (map is Map<String, dynamic>) {
        final snap = MovieHomeSnapshot.fromJson(map);
        return snap.hasAnyData ? snap : null;
      }
    } catch (_) {}
    return null;
  }

  static TvHomeSnapshot? _parseTvHome(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      if (map is Map<String, dynamic>) {
        final snap = TvHomeSnapshot.fromJson(map);
        return snap.hasAnyData ? snap : null;
      }
    } catch (_) {}
    return null;
  }

  static RankHomeSnapshot? _parseRankHome(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      if (map is Map<String, dynamic>) {
        final snap = RankHomeSnapshot.fromJson(map);
        return snap.hasAnyData ? snap : null;
      }
    } catch (_) {}
    return null;
  }
}

List<SubjectItem> _decodeSubjects(dynamic raw) {
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .map((e) => SubjectItem.fromJson(Map<String, dynamic>.from(e)))
      .where((s) => s.id.isNotEmpty)
      .toList();
}

List<RankBoard> _decodeBoards(dynamic raw) {
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .map((e) => RankBoard.fromCacheJson(Map<String, dynamic>.from(e)))
      .where((b) => b.id.isNotEmpty)
      .toList();
}

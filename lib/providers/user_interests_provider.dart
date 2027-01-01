import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_logger.dart';
import '../models/douban_models.dart';
import '../services/douban_api.dart';
import 'app_providers.dart';

/// Global reactive map of `subjectId -> UserInterest` (wish / doing / done)
/// backed by local disk cache + paginated full-history Douban account sync.
class UserInterestsNotifier extends StateNotifier<Map<String, UserInterest>> {
  UserInterestsNotifier(
    this._api, {
    SharedPreferences? prefs,
    DoubanUser? initialUser,
    this.pageDelay = const Duration(milliseconds: 120),
    this.maxItemsPerBucket = 2500,
    this.startupSyncDelay = Duration.zero,
    this.syncCooldown = Duration.zero,
  })  : _prefs = prefs,
        _currentUid = initialUser?.uid ?? '',
        super(_loadSync(prefs, initialUser?.uid ?? '')) {
    if (_currentUid.isNotEmpty) {
      _scheduleStartupSync(_currentUid);
    }
  }

  static const _kCachePrefix = 'douban_user_interests_v1_';
  static const _kMetaPrefix = 'douban_user_interests_meta_v1_';
  static const _kLastSyncPrefix = 'douban_user_interests_last_sync_v1_';
  static const int _pageSize = 50;

  static const List<(String, String)> _syncBuckets = [
    ('movie', 'done'),
    ('movie', 'wish'),
    ('movie', 'doing'),
    ('tv', 'done'),
    ('tv', 'wish'),
    ('tv', 'doing'),
  ];

  final DoubanApi _api;
  final Duration pageDelay;
  final int maxItemsPerBucket;
  final Duration startupSyncDelay;
  final Duration syncCooldown;

  SharedPreferences? _prefs;
  String _currentUid;
  bool _syncing = false;
  int _syncEpoch = 0;
  Timer? _startupSyncTimer;

  void _scheduleStartupSync(String uid) {
    _startupSyncTimer?.cancel();
    if (startupSyncDelay <= Duration.zero) {
      unawaited(syncFromServer(uid));
      return;
    }
    _startupSyncTimer = Timer(startupSyncDelay, () {
      if (_currentUid == uid && mounted) {
        unawaited(syncFromServer(uid));
      }
    });
  }

  @override
  void dispose() {
    _startupSyncTimer?.cancel();
    super.dispose();
  }
  final Set<String> _localMutations = {};
  final Set<String> _removedIds = {};
  bool _signedOut = false;

  /// Subject IDs explicitly removed by the user in this session so stale
  /// `SubjectItem.userInterest` snapshots cannot resurrect deleted marks.
  Set<String> get removedIds => Set<String>.unmodifiable(_removedIds);

  /// True after an active user explicitly signs out in this session.
  bool get signedOut => _signedOut;

  static Map<String, UserInterest> _loadSync(
    SharedPreferences? prefs,
    String uid,
  ) {
    if (prefs == null || uid.isEmpty) return const {};
    final raw = prefs.getString('$_kCachePrefix$uid');
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final map = <String, UserInterest>{};
      for (final entry in decoded.entries) {
        final key = entry.key.toString();
        final val = entry.value;
        if (key.isNotEmpty && val is Map) {
          final interest = UserInterest.fromJson(Map<String, dynamic>.from(val));
          if (interest.status.isNotEmpty) {
            map[key] = interest;
          }
        }
      }
      return map;
    } catch (_) {
      return const {};
    }
  }

  Future<SharedPreferences> _getPrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  Future<Map<String, int>> _loadSyncedTotals(String uid) async {
    try {
      final prefs = await _getPrefs();
      final raw = prefs.getString('$_kMetaPrefix$uid');
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return decoded.map(
        (k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 0),
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveSyncedTotals(String uid, Map<String, int> totals) async {
    if (uid.isEmpty) return;
    try {
      final prefs = await _getPrefs();
      await prefs.setString('$_kMetaPrefix$uid', jsonEncode(totals));
    } catch (_) {}
  }

  Future<void> _persist() async {
    final uid = _currentUid;
    if (uid.isEmpty) return;
    try {
      final prefs = await _getPrefs();
      final encoded = <String, dynamic>{};
      for (final e in state.entries) {
        encoded[e.key] = e.value.toJson();
      }
      await prefs.setString('$_kCachePrefix$uid', jsonEncode(encoded));
    } catch (_) {}
  }

  Future<void> onAuthChanged(DoubanUser? user) async {
    final nextUid = user?.uid ?? '';
    if (nextUid == _currentUid) return;
    _startupSyncTimer?.cancel();
    _syncEpoch++;
    _syncing = false;
    _currentUid = nextUid;
    _localMutations.clear();
    _removedIds.clear();
    if (nextUid.isEmpty) {
      _signedOut = true;
      state = const {};
      return;
    }
    _signedOut = false;
    final prefs = await _getPrefs();
    if (_currentUid != nextUid) return;
    state = _loadSync(prefs, nextUid);
    unawaited(syncFromServer(nextUid));
  }

  Future<void> ensureSynced(String uid, {bool forceFull = false}) async {
    if (uid.isEmpty || uid != _currentUid) return;
    await syncFromServer(uid, forceFull: forceFull);
  }

  /// Syncs the user's wish/doing/done lists for both movie and tv.
  /// - Always fetches page 1 (latest 50) per bucket immediately.
  /// - When a bucket has not yet completed a full historical crawl (or its
  ///   remote total grew/changed, or [forceFull] is true), paginates through
  ///   all remaining pages in the background and persists progressively so
  ///   older classics (e.g. Top 250) light up as "已看" immediately.
  Future<void> syncFromServer(String uid, {bool forceFull = false}) async {
    if (uid.isEmpty || uid != _currentUid) return;
    if (_syncing && !forceFull) return;
    if (!forceFull && state.isNotEmpty && syncCooldown > Duration.zero) {
      try {
        final prefs = await _getPrefs();
        final lastMs = prefs.getInt('$_kLastSyncPrefix$uid') ?? 0;
        if (lastMs > 0) {
          final elapsed = DateTime.now().millisecondsSinceEpoch - lastMs;
          if (elapsed >= 0 && elapsed < syncCooldown.inMilliseconds) {
            return;
          }
        }
      } catch (_) {}
    }
    final epoch = ++_syncEpoch;
    _syncing = true;
    _localMutations.clear();
    try {
      final syncedTotals = await _loadSyncedTotals(uid);
      final merged = Map<String, UserInterest>.from(state);

      // Step 1: Fetch page 1 of all 6 buckets in parallel for instant freshness.
      final firstPages = await Future.wait(
        _syncBuckets.map(
          (b) => _api
              .fetchUserInterests(
                uid,
                type: b.$1,
                status: b.$2,
                start: 0,
                count: _pageSize,
              )
              .catchError((_) => (<UserInterest>[], -1)),
        ),
      );
      if (_currentUid != uid || epoch != _syncEpoch) return;

      final bucketsNeedingFullCrawl = <(String, String, int, int)>[];
      for (var i = 0; i < _syncBuckets.length; i++) {
        final (type, status) = _syncBuckets[i];
        final (items, total) = firstPages[i];
        if (total < 0) continue; // network error on this bucket
        _mergeItems(merged, items, fallbackStatus: status);

        final bucketKey = '$type:$status';
        final prevSyncedTotal = syncedTotals[bucketKey] ?? -1;
        final fetched = items.length;
        final cappedTotal = total.clamp(0, maxItemsPerBucket);

        if (fetched >= cappedTotal) {
          syncedTotals[bucketKey] = total;
        } else if (forceFull || prevSyncedTotal != total) {
          bucketsNeedingFullCrawl.add((type, status, fetched, total));
        }
      }

      _commitMerged(merged);
      await _persist();
      await _saveSyncedTotals(uid, syncedTotals);

      // Step 2: Paginate remaining historical pages sequentially (prioritizing
      // movie:done first so Top 250 classics appear fastest).
      for (final (type, status, initialStart, total)
          in bucketsNeedingFullCrawl) {
        if (_currentUid != uid || epoch != _syncEpoch) return;
        final bucketKey = '$type:$status';
        final cappedTotal = total.clamp(0, maxItemsPerBucket);
        var start = initialStart;
        var pagesSinceFlush = 0;
        var completed = true;

        while (start < cappedTotal && _currentUid == uid && epoch == _syncEpoch) {
          if (pageDelay > Duration.zero) {
            await Future<void>.delayed(pageDelay);
          }
          if (_currentUid != uid || epoch != _syncEpoch) return;

          try {
            final (items, _) = await _api.fetchUserInterests(
              uid,
              type: type,
              status: status,
              start: start,
              count: _pageSize,
            );
            if (_currentUid != uid || epoch != _syncEpoch) return;
            if (items.isEmpty) break;
            _mergeItems(merged, items, fallbackStatus: status);
            start += items.length;
            pagesSinceFlush++;

            if (pagesSinceFlush >= 4) {
              pagesSinceFlush = 0;
              _commitMerged(merged);
              await _persist();
            }
          } catch (_) {
            completed = false;
            break;
          }
        }

        if (_currentUid != uid || epoch != _syncEpoch) return;
        _commitMerged(merged);
        await _persist();
        if (completed) {
          syncedTotals[bucketKey] = total;
          await _saveSyncedTotals(uid, syncedTotals);
        }
      }

      try {
        final prefs = await _getPrefs();
        await prefs.setInt(
          '$_kLastSyncPrefix$uid',
          DateTime.now().millisecondsSinceEpoch,
        );
      } catch (_) {}
      AppLogger.instance.info(
        'Interests',
        '已同步个人全部标记缓存: ${merged.length} 部影视',
      );
    } catch (_) {
      // 静默降级，保留本地缓存
    } finally {
      if (epoch == _syncEpoch) {
        _syncing = false;
      }
    }
  }

  void _commitMerged(Map<String, UserInterest> merged) {
    final next = Map<String, UserInterest>.from(merged);
    // Preserve any local user mutations made while background sync was in flight.
    for (final id in _localMutations) {
      final live = state[id];
      if (live != null) {
        next[id] = live;
      } else {
        next.remove(id);
      }
    }
    state = next;
  }

  static void _mergeItems(
    Map<String, UserInterest> target,
    List<UserInterest> items, {
    required String fallbackStatus,
  }) {
    for (final item in items) {
      final sid = item.subject?.id ?? '';
      if (sid.isEmpty) continue;
      final effectiveStatus =
          item.status.isNotEmpty ? item.status : fallbackStatus;
      target[sid] = UserInterest(
        status: effectiveStatus,
        rating: item.rating,
        comment: item.comment,
        tags: item.tags,
        createTime: item.createTime,
      );
    }
  }

  /// Absorbs any `userInterest` embedded in API subject responses.
  void recordFromSubjects(Iterable<SubjectItem> items) {
    if (_currentUid.isEmpty) return;
    Map<String, UserInterest>? updated;
    for (final item in items) {
      final interest = item.userInterest;
      if (item.id.isEmpty ||
          interest == null ||
          interest.status.isEmpty ||
          _removedIds.contains(item.id)) {
        continue;
      }
      final prev = state[item.id];
      if (prev == null ||
          prev.status != interest.status ||
          (interest.rating > 0 && prev.rating != interest.rating) ||
          (interest.comment.isNotEmpty && prev.comment != interest.comment)) {
        updated ??= Map<String, UserInterest>.from(state);
        updated[item.id] = UserInterest(
          status: interest.status,
          rating: interest.rating > 0 ? interest.rating : (prev?.rating ?? 0),
          comment: interest.comment.isNotEmpty
              ? interest.comment
              : (prev?.comment ?? ''),
          tags: interest.tags.isNotEmpty
              ? interest.tags
              : (prev?.tags ?? const []),
          createTime: interest.createTime.isNotEmpty
              ? interest.createTime
              : (prev?.createTime ?? ''),
        );
      }
    }
    if (updated != null) {
      state = updated;
      unawaited(_persist());
    }
  }

  /// One-tap toggle for 「想看」: marks 'wish' if not wish, or removes if already wish.
  /// Returns `true` if now marked as wish, `false` if removed.
  Future<bool> quickToggleWish(String subjectId) async {
    _localMutations.add(subjectId);
    final prev = state[subjectId];
    final wasWish = prev?.status == 'wish';
    if (wasWish) {
      _removedIds.add(subjectId);
      final next = Map<String, UserInterest>.from(state)..remove(subjectId);
      state = next;
      try {
        final ok = await _api.removeInterest(subjectId);
        if (!ok) {
          throw StateError('取消想看失败，请重试');
        }
        await _persist();
        return false;
      } catch (e) {
        _removedIds.remove(subjectId);
        final rollback = Map<String, UserInterest>.from(state);
        if (prev != null) rollback[subjectId] = prev;
        state = rollback;
        rethrow;
      }
    } else {
      _removedIds.remove(subjectId);
      final optimistic = const UserInterest(status: 'wish');
      state = {...state, subjectId: optimistic};
      try {
        await _api.submitInterest(subjectId: subjectId, status: 'wish');
        await _persist();
        return true;
      } catch (e) {
        final rollback = Map<String, UserInterest>.from(state);
        if (prev != null) {
          rollback[subjectId] = prev;
        } else {
          rollback.remove(subjectId);
        }
        state = rollback;
        rethrow;
      }
    }
  }

  Future<void> submitInterest({
    required String subjectId,
    required String status,
    int rating = 0,
    String comment = '',
    String tags = '',
  }) async {
    _localMutations.add(subjectId);
    await _api.submitInterest(
      subjectId: subjectId,
      status: status,
      rating: rating,
      comment: comment,
      tags: tags,
    );
    _removedIds.remove(subjectId);
    state = {
      ...state,
      subjectId: UserInterest(
        status: status,
        rating: status == 'wish' ? 0 : rating,
        comment: comment.trim(),
        tags: tags
            .trim()
            .split(RegExp(r'\s+'))
            .where((e) => e.isNotEmpty)
            .toList(),
      ),
    };
    await _persist();
  }

  Future<void> removeInterest(String subjectId) async {
    _localMutations.add(subjectId);
    final ok = await _api.removeInterest(subjectId);
    if (!ok) {
      throw StateError('删除标记失败，请重试');
    }
    _removedIds.add(subjectId);
    final next = Map<String, UserInterest>.from(state)..remove(subjectId);
    state = next;
    await _persist();
  }
}

final userInterestsProvider =
    StateNotifierProvider<UserInterestsNotifier, Map<String, UserInterest>>(
  (ref) {
    final api = ref.watch(doubanApiProvider);
    final prefs = ref.watch(sharedPreferencesProvider);
    final initialUser = ref.read(authProvider);
    final notifier = UserInterestsNotifier(
      api,
      prefs: prefs,
      initialUser: initialUser,
      startupSyncDelay: const Duration(milliseconds: 1800),
      syncCooldown: const Duration(minutes: 5),
    );
    ref.listen<DoubanUser?>(authProvider, (_, next) {
      unawaited(notifier.onAuthChanged(next));
    });
    return notifier;
  },
);

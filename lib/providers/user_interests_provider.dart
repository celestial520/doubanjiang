import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_logger.dart';
import '../models/douban_models.dart';
import '../services/douban_api.dart';
import 'app_providers.dart';

/// Global reactive map of `subjectId -> UserInterest` (wish / doing / done)
/// backed by local disk cache + background Douban account sync.
class UserInterestsNotifier extends StateNotifier<Map<String, UserInterest>> {
  UserInterestsNotifier(
    this._api, {
    SharedPreferences? prefs,
    DoubanUser? initialUser,
  })  : _prefs = prefs,
        _currentUid = initialUser?.uid ?? '',
        super(_loadSync(prefs, initialUser?.uid ?? '')) {
    if (_currentUid.isNotEmpty) {
      unawaited(syncFromServer(_currentUid));
    }
  }

  static const _kCachePrefix = 'douban_user_interests_v1_';

  final DoubanApi _api;
  SharedPreferences? _prefs;
  String _currentUid;
  bool _syncing = false;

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
    _currentUid = nextUid;
    if (nextUid.isEmpty) {
      state = const {};
      return;
    }
    final prefs = await _getPrefs();
    state = _loadSync(prefs, nextUid);
    unawaited(syncFromServer(nextUid));
  }

  /// Syncs the user's recent wish/doing/done lists for both movie and tv
  /// without blocking UI rendering.
  Future<void> syncFromServer(String uid) async {
    if (uid.isEmpty || _syncing) return;
    _syncing = true;
    try {
      final pairs = const [
        ('movie', 'done'),
        ('movie', 'wish'),
        ('movie', 'doing'),
        ('tv', 'done'),
        ('tv', 'wish'),
        ('tv', 'doing'),
      ];
      final results = await Future.wait(
        pairs.map(
          (p) => _api
              .fetchUserInterests(uid, type: p.$1, status: p.$2, start: 0, count: 50)
              .catchError((_) => (<UserInterest>[], 0)),
        ),
      );
      if (_currentUid != uid) return;
      final merged = Map<String, UserInterest>.from(state);
      for (var i = 0; i < results.length; i++) {
        final fallbackStatus = pairs[i].$2;
        for (final item in results[i].$1) {
          final sid = item.subject?.id ?? '';
          if (sid.isEmpty) continue;
          final effectiveStatus =
              item.status.isNotEmpty ? item.status : fallbackStatus;
          merged[sid] = UserInterest(
            status: effectiveStatus,
            rating: item.rating,
            comment: item.comment,
            tags: item.tags,
            createTime: item.createTime,
          );
        }
      }
      state = merged;
      await _persist();
      AppLogger.instance.info(
        'Interests',
        '已同步个人标记缓存: ${merged.length} 部影视',
      );
    } catch (_) {
      // 静默降级，保留本地缓存
    } finally {
      _syncing = false;
    }
  }

  /// Absorbs any `userInterest` embedded in API subject responses.
  void recordFromSubjects(Iterable<SubjectItem> items) {
    if (_currentUid.isEmpty) return;
    Map<String, UserInterest>? updated;
    for (final item in items) {
      final interest = item.userInterest;
      if (item.id.isEmpty || interest == null || interest.status.isEmpty) {
        continue;
      }
      final prev = state[item.id];
      if (prev == null ||
          prev.status != interest.status ||
          prev.rating != interest.rating ||
          prev.comment != interest.comment) {
        updated ??= Map<String, UserInterest>.from(state);
        updated[item.id] = UserInterest(
          status: interest.status,
          rating: interest.rating,
          comment: interest.comment,
          tags: interest.tags,
          createTime: interest.createTime,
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
    final prev = state[subjectId];
    final wasWish = prev?.status == 'wish';
    if (wasWish) {
      final next = Map<String, UserInterest>.from(state)..remove(subjectId);
      state = next;
      try {
        await _api.removeInterest(subjectId);
        await _persist();
        return false;
      } catch (e) {
        final rollback = Map<String, UserInterest>.from(state);
        if (prev != null) rollback[subjectId] = prev;
        state = rollback;
        rethrow;
      }
    } else {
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
    await _api.submitInterest(
      subjectId: subjectId,
      status: status,
      rating: rating,
      comment: comment,
      tags: tags,
    );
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
    await _api.removeInterest(subjectId);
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
    );
    ref.listen<DoubanUser?>(authProvider, (_, next) {
      unawaited(notifier.onAuthChanged(next));
    });
    return notifier;
  },
);

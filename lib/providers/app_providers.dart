import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_logger.dart';
import '../models/douban_models.dart';
import '../services/app_settings.dart';
import '../services/auth_storage.dart';
import '../services/douban_api.dart';
import '../services/page_cache_service.dart';
import '../services/update_repository.dart';
import '../services/webdav_service.dart';

/// Pre-warmed in `main()` before `runApp()` so settings, auth cookies, and
/// home-screen disk caches are available synchronously on frame 1.
final sharedPreferencesProvider = Provider<SharedPreferences?>((ref) => null);

final pageCacheProvider = Provider<PageCacheService>((ref) {
  return PageCacheService(ref.watch(sharedPreferencesProvider));
});

final doubanApiProvider = Provider<DoubanApi>((ref) => DoubanApi());

final updateRepositoryProvider =
    Provider<UpdateRepository>((ref) => UpdateRepository());

final webDavServiceProvider = Provider<WebDavService>((ref) => WebDavService());

class SettingsNotifier extends StateNotifier<AppSettings> {
  SettingsNotifier(this._api, {SharedPreferences? prefs})
      : super(prefs != null ? AppSettings.loadSync(prefs) : const AppSettings()) {
    if (prefs != null) {
      _api.setBaseUrl(state.effectiveDoubanBaseUrl);
    } else {
      _load();
    }
  }

  final DoubanApi _api;

  Future<void> _load() async {
    final loaded = await AppSettings.load();
    _api.setBaseUrl(loaded.effectiveDoubanBaseUrl);
    state = loaded;
  }

  Future<void> _persist(AppSettings next) async {
    state = next;
    _api.setBaseUrl(next.effectiveDoubanBaseUrl);
    await next.save();
  }

  Future<void> setThemeMode(ThemeMode mode) =>
      _persist(state.copyWith(themeMode: mode));

  Future<void> setAutoCheckUpdate(bool enabled) =>
      _persist(state.copyWith(autoCheckUpdate: enabled));

  Future<void> setDownloadMirror(DownloadMirror mirror) =>
      _persist(state.copyWith(downloadMirror: mirror));

  Future<void> setDoubanApiRoute(
    DoubanApiRoute route, {
    String? customBaseUrl,
  }) =>
      _persist(
        state.copyWith(
          doubanApiRoute: route,
          customApiBaseUrl: customBaseUrl ?? state.customApiBaseUrl,
        ),
      );

  Future<void> setCollectionGridMode(bool gridMode) =>
      _persist(state.copyWith(collectionGridMode: gridMode));

  Future<void> applyRestoredSettings(AppSettings restored) =>
      _persist(restored);
}

final settingsProvider =
    StateNotifierProvider<SettingsNotifier, AppSettings>((ref) {
  return SettingsNotifier(
    ref.watch(doubanApiProvider),
    prefs: ref.watch(sharedPreferencesProvider),
  );
});

final themeModeProvider = Provider<ThemeMode>((ref) {
  return ref.watch(settingsProvider.select((s) => s.themeMode));
});

class AuthNotifier extends StateNotifier<DoubanUser?> {
  AuthNotifier(this._api, {SharedPreferences? prefs})
      : super(prefs != null ? AuthStorage.loadUserSync(prefs) : null) {
    if (prefs != null) {
      final user = state;
      if (user != null) {
        _api.setAuth(cookies: user.cookies, ck: user.ck);
        AppLogger.instance.info('Auth', '已同步恢复本地登录账号: uid=${user.uid}');
      }
    } else {
      _restore();
    }
  }

  final DoubanApi _api;

  Future<void> _restore() async {
    final user = await AuthStorage.loadUser();
    if (user != null) {
      _api.setAuth(cookies: user.cookies, ck: user.ck);
      state = user;
      AppLogger.instance.info('Auth', '已恢复本地登录账号: uid=${user.uid}');
    }
  }

  Future<DoubanUser> signInWithCookies(String rawCookies) async {
    final cookies = rawCookies.trim();
    final uid = AuthStorage.extractUidFromCookies(cookies);
    if (uid.isEmpty) {
      throw StateError('Cookie 中未找到 dbcl2 登录凭证，请确认已成功登录豆瓣');
    }
    final ck = AuthStorage.extractCkFromCookies(cookies);
    DoubanUser profile;
    try {
      profile = await _api.fetchUserProfile(uid, overrideCookies: cookies);
    } catch (_) {
      profile = DoubanUser(
        uid: uid,
        name: '豆友$uid',
        cookies: cookies,
        ck: ck,
      );
    }
    _api.setAuth(cookies: profile.cookies, ck: profile.ck);
    await AuthStorage.saveUser(profile);
    state = profile;
    AppLogger.instance.info('Auth', '登录成功: uid=${profile.uid}');
    return profile;
  }

  Future<void> restoreUser(DoubanUser user) async {
    _api.setAuth(cookies: user.cookies, ck: user.ck);
    await AuthStorage.saveUser(user);
    state = user;
    AppLogger.instance.info('Auth', '已从备份恢复账号: uid=${user.uid}');
  }

  bool _profileRefreshedThisSession = false;

  /// Silently refreshes the logged-in user's profile (avatar/nickname) once
  /// per session so cached profiles with missing/stale avatars self-heal.
  Future<void> refreshProfileIfNeeded({bool force = false}) async {
    final user = state;
    if (user == null) return;
    final avatarInvalid = DoubanApi.normalizeAvatarUrl(user.avatar).isEmpty;
    if (!force && _profileRefreshedThisSession && !avatarInvalid) return;
    _profileRefreshedThisSession = true;
    try {
      final fresh = await _api.fetchUserProfile(
        user.uid,
        overrideCookies: user.cookies,
      );
      if (state?.uid != user.uid) return;
      final merged = user.copyWith(
        name: fresh.name.isNotEmpty ? fresh.name : user.name,
        avatar: fresh.avatar.isNotEmpty ? fresh.avatar : user.avatar,
        intro: fresh.intro.isNotEmpty ? fresh.intro : user.intro,
        locName: fresh.locName.isNotEmpty ? fresh.locName : user.locName,
      );
      if (merged.avatar != user.avatar || merged.name != user.name) {
        await AuthStorage.saveUser(merged);
        state = merged;
      }
    } catch (_) {}
  }

  Future<void> signOut() async {
    _profileRefreshedThisSession = false;
    _api.clearAuth();
    await AuthStorage.clearUser();
    state = null;
    AppLogger.instance.info('Auth', '已退出豆瓣账号');
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, DoubanUser?>((ref) {
  return AuthNotifier(
    ref.watch(doubanApiProvider),
    prefs: ref.watch(sharedPreferencesProvider),
  );
});

class SearchHistoryNotifier extends StateNotifier<List<String>> {
  SearchHistoryNotifier() : super(const []) {
    _load();
  }

  Future<void> _load() async {
    state = await AuthStorage.loadSearchHistory();
  }

  Future<void> add(String query) async {
    state = await AuthStorage.addSearchHistory(query);
  }

  Future<void> replaceAll(List<String> items) async {
    state = await AuthStorage.replaceSearchHistory(items);
  }

  Future<void> clear() async {
    await AuthStorage.clearSearchHistory();
    state = const [];
  }
}

final searchHistoryProvider =
    StateNotifierProvider<SearchHistoryNotifier, List<String>>((ref) {
  return SearchHistoryNotifier();
});

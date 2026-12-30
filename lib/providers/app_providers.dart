import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/douban_models.dart';
import '../services/auth_storage.dart';
import '../services/douban_api.dart';

final doubanApiProvider = Provider<DoubanApi>((ref) => DoubanApi());

class AuthNotifier extends StateNotifier<DoubanUser?> {
  AuthNotifier(this._api) : super(null) {
    _restore();
  }

  final DoubanApi _api;

  Future<void> _restore() async {
    final user = await AuthStorage.loadUser();
    if (user != null) {
      _api.setAuth(cookies: user.cookies, ck: user.ck);
      state = user;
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
    return profile;
  }

  Future<void> signOut() async {
    _api.clearAuth();
    await AuthStorage.clearUser();
    state = null;
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, DoubanUser?>((ref) {
  return AuthNotifier(ref.watch(doubanApiProvider));
});

class ThemeModeNotifier extends StateNotifier<ThemeMode> {
  ThemeModeNotifier() : super(ThemeMode.system) {
    _load();
  }

  Future<void> _load() async {
    state = await AuthStorage.loadThemeMode();
  }

  Future<void> setMode(ThemeMode mode) async {
    state = mode;
    await AuthStorage.saveThemeMode(mode);
  }
}

final themeModeProvider = StateNotifierProvider<ThemeModeNotifier, ThemeMode>((ref) {
  return ThemeModeNotifier();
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

  Future<void> clear() async {
    await AuthStorage.clearSearchHistory();
    state = const [];
  }
}

final searchHistoryProvider =
    StateNotifierProvider<SearchHistoryNotifier, List<String>>((ref) {
  return SearchHistoryNotifier();
});

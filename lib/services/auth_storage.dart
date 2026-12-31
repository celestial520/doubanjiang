import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/douban_models.dart';

class AuthStorage {
  static const _kUser = 'douban_user_v1';
  static const _kSearchHistory = 'douban_search_history_v1';
  static const _kThemeMode = 'douban_theme_mode_v1';
  static const int maxHistory = 15;

  static String extractUidFromCookies(String cookies) {
    final m = RegExp(r'dbcl2="?(\d+):').firstMatch(cookies);
    if (m != null) return m.group(1) ?? '';
    return '';
  }

  static String extractCkFromCookies(String cookies) {
    final m = RegExp(r'(?:^|;\s*)ck="?([^";\s]+)"?').firstMatch(cookies);
    if (m != null) return m.group(1) ?? '';
    return '';
  }

  static DoubanUser? loadUserSync(SharedPreferences prefs) {
    final raw = prefs.getString(_kUser);
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final cookies = map['cookies']?.toString() ?? '';
      final uid = map['uid']?.toString() ?? extractUidFromCookies(cookies);
      if (uid.isEmpty || cookies.isEmpty) return null;
      return DoubanUser(
        uid: uid,
        name: map['name']?.toString() ?? '豆友$uid',
        avatar: map['avatar']?.toString() ?? '',
        intro: map['intro']?.toString() ?? '',
        locName: map['locName']?.toString() ?? '',
        cookies: cookies,
        ck: map['ck']?.toString() ?? extractCkFromCookies(cookies),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<DoubanUser?> loadUser() async {
    final prefs = await SharedPreferences.getInstance();
    return loadUserSync(prefs);
  }

  static Future<void> saveUser(DoubanUser user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kUser,
      jsonEncode({
        'uid': user.uid,
        'name': user.name,
        'avatar': user.avatar,
        'intro': user.intro,
        'locName': user.locName,
        'cookies': user.cookies,
        'ck': user.ck,
      }),
    );
  }

  static Future<void> clearUser() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kUser);
  }

  static Future<List<String>> loadSearchHistory() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_kSearchHistory) ?? const [];
  }

  static Future<List<String>> addSearchHistory(String query) async {
    final q = query.trim();
    if (q.isEmpty) return loadSearchHistory();
    final prefs = await SharedPreferences.getInstance();
    final list = (prefs.getStringList(_kSearchHistory) ?? const []).toList();
    list.removeWhere((e) => e == q);
    list.insert(0, q);
    if (list.length > maxHistory) {
      list.removeRange(maxHistory, list.length);
    }
    await prefs.setStringList(_kSearchHistory, list);
    return list;
  }

  static Future<void> clearSearchHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kSearchHistory);
  }

  static Future<List<String>> replaceSearchHistory(List<String> items) async {
    final prefs = await SharedPreferences.getInstance();
    final cleaned = <String>[];
    for (final raw in items) {
      final s = raw.trim();
      if (s.isNotEmpty && !cleaned.contains(s)) {
        cleaned.add(s);
        if (cleaned.length >= maxHistory) break;
      }
    }
    await prefs.setStringList(_kSearchHistory, cleaned);
    return cleaned;
  }

  static Future<ThemeMode> loadThemeMode() async {
    final prefs = await SharedPreferences.getInstance();
    switch (prefs.getString(_kThemeMode)) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  static Future<void> saveThemeMode(ThemeMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    final val = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await prefs.setString(_kThemeMode, val);
  }
}

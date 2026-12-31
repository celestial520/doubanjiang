import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'update_repository.dart';

const String kOfficialDoubanApiBase = 'https://m.douban.com/rexxar/api/v2';

enum DoubanApiRoute {
  official('豆瓣官方直连 (m.douban.com)', kOfficialDoubanApiBase),
  custom('自定义反代线路', '');

  const DoubanApiRoute(this.label, this.defaultBaseUrl);

  final String label;
  final String defaultBaseUrl;

  static DoubanApiRoute fromName(String? name) {
    for (final v in values) {
      if (v.name == name) return v;
    }
    return DoubanApiRoute.official;
  }
}

class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.autoCheckUpdate = true,
    this.downloadMirror = DownloadMirror.ghProxyEdgeOneOrg,
    this.doubanApiRoute = DoubanApiRoute.official,
    this.customApiBaseUrl = '',
    this.collectionGridMode = false,
  });

  static const String _kPrefKey = 'douban_app_settings_v1';
  static const String _kLegacyThemeKey = 'douban_theme_mode_v1';

  final ThemeMode themeMode;
  final bool autoCheckUpdate;
  final DownloadMirror downloadMirror;
  final DoubanApiRoute doubanApiRoute;
  final String customApiBaseUrl;
  final bool collectionGridMode;

  String get effectiveDoubanBaseUrl {
    if (doubanApiRoute == DoubanApiRoute.custom) {
      final clean = normalizeBaseUrl(customApiBaseUrl);
      if (clean.isNotEmpty) return clean;
    }
    return kOfficialDoubanApiBase;
  }

  static String normalizeBaseUrl(String raw) {
    var s = raw.trim();
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    if (s.isNotEmpty && !s.startsWith('http://') && !s.startsWith('https://')) {
      s = 'https://$s';
    }
    return s;
  }

  AppSettings copyWith({
    ThemeMode? themeMode,
    bool? autoCheckUpdate,
    DownloadMirror? downloadMirror,
    DoubanApiRoute? doubanApiRoute,
    String? customApiBaseUrl,
    bool? collectionGridMode,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      autoCheckUpdate: autoCheckUpdate ?? this.autoCheckUpdate,
      downloadMirror: downloadMirror ?? this.downloadMirror,
      doubanApiRoute: doubanApiRoute ?? this.doubanApiRoute,
      customApiBaseUrl: customApiBaseUrl ?? this.customApiBaseUrl,
      collectionGridMode: collectionGridMode ?? this.collectionGridMode,
    );
  }

  Map<String, dynamic> toJson() => {
    'themeMode': themeMode.name,
    'autoCheckUpdate': autoCheckUpdate,
    'downloadMirror': downloadMirror.name,
    'doubanApiRoute': doubanApiRoute.name,
    'customApiBaseUrl': customApiBaseUrl.trim(),
    'collectionGridMode': collectionGridMode,
  };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final tm = switch (json['themeMode']?.toString()) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    return AppSettings(
      themeMode: tm,
      autoCheckUpdate: json['autoCheckUpdate'] is bool
          ? json['autoCheckUpdate'] as bool
          : true,
      downloadMirror: DownloadMirror.fromName(
        json['downloadMirror']?.toString(),
      ),
      doubanApiRoute: DoubanApiRoute.fromName(
        json['doubanApiRoute']?.toString(),
      ),
      customApiBaseUrl: json['customApiBaseUrl']?.toString().trim() ?? '',
      collectionGridMode: json['collectionGridMode'] is bool
          ? json['collectionGridMode'] as bool
          : false,
    );
  }

  static AppSettings loadSync(SharedPreferences prefs) {
    final raw = prefs.getString(_kPrefKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return AppSettings.fromJson(Map<String, dynamic>.from(decoded));
        }
      } catch (_) {}
    }
    // Migrate legacy v0.1.0 themeMode key smoothly
    final legacyTheme = switch (prefs.getString(_kLegacyThemeKey)) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    return AppSettings(themeMode: legacyTheme);
  }

  static Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return loadSync(prefs);
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kPrefKey, jsonEncode(toJson()));
  }
}

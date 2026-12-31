import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/app_logger.dart';
import '../models/douban_models.dart';
import 'app_settings.dart';
import 'auth_storage.dart';

class BackupRestoreSummary {
  const BackupRestoreSummary({
    required this.restoredSettings,
    required this.restoredHistoryCount,
    required this.restoredAccount,
    this.restoredUid,
  });

  final bool restoredSettings;
  final int restoredHistoryCount;
  final bool restoredAccount;
  final String? restoredUid;
}

class ParsedBackupPayload {
  const ParsedBackupPayload({
    required this.schemaVersion,
    required this.exportedAt,
    this.settings,
    this.searchHistory = const [],
    this.account,
  });

  final int schemaVersion;
  final String exportedAt;
  final AppSettings? settings;
  final List<String> searchHistory;
  final DoubanUser? account;
}

/// 豆瓣酱本地/云端 JSON 备份与恢复（WebDAV 凭证绝不写入备份文件）。
class BackupService {
  static const int currentSchemaVersion = 1;
  static const String appId = 'doubanjiang';
  static const _shareChannel =
      MethodChannel('com.celestial520.doubanjiang/share');

  static String encodeBackupJson({
    required AppSettings settings,
    required List<String> searchHistory,
    DoubanUser? user,
    bool includeCredentials = true,
  }) {
    final payload = <String, dynamic>{
      'app': appId,
      'schemaVersion': currentSchemaVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'settings': settings.toJson(),
      'searchHistory': searchHistory,
      if (includeCredentials && user != null)
        'account': {
          'uid': user.uid,
          'name': user.name,
          'avatar': user.avatar,
          'intro': user.intro,
          'locName': user.locName,
          'cookies': user.cookies,
          'ck': user.ck,
        },
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  static ParsedBackupPayload parseBackupJson(String rawJson) {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('备份文件内容为空');
    }
    final decoded = jsonDecode(trimmed);
    if (decoded is! Map) {
      throw const FormatException('备份文件格式无效：根节点必须是 JSON 对象');
    }
    final map = Map<String, dynamic>.from(decoded);
    final app = map['app']?.toString() ?? '';
    if (app != appId) {
      throw FormatException('不是有效的豆瓣酱备份文件（app=$app）');
    }
    final schemaVersion = (map['schemaVersion'] as num?)?.toInt() ?? 0;
    if (schemaVersion <= 0 || schemaVersion > currentSchemaVersion) {
      throw FormatException('不支持的备份版本（v$schemaVersion）');
    }

    AppSettings? settings;
    if (map['settings'] is Map) {
      settings = AppSettings.fromJson(
        Map<String, dynamic>.from(map['settings'] as Map),
      );
    }

    final history = <String>[];
    if (map['searchHistory'] is List) {
      for (final e in map['searchHistory'] as List) {
        final s = e?.toString().trim() ?? '';
        if (s.isNotEmpty) history.add(s);
      }
    }

    DoubanUser? account;
    if (map['account'] is Map) {
      final acc = Map<String, dynamic>.from(map['account'] as Map);
      final cookies = acc['cookies']?.toString() ?? '';
      final uid = acc['uid']?.toString().trim().isNotEmpty == true
          ? acc['uid'].toString().trim()
          : AuthStorage.extractUidFromCookies(cookies);
      if (uid.isNotEmpty && cookies.isNotEmpty) {
        account = DoubanUser(
          uid: uid,
          name: acc['name']?.toString() ?? '豆友$uid',
          avatar: acc['avatar']?.toString() ?? '',
          intro: acc['intro']?.toString() ?? '',
          locName: acc['locName']?.toString() ?? '',
          cookies: cookies,
          ck: acc['ck']?.toString() ?? AuthStorage.extractCkFromCookies(cookies),
        );
      }
    }

    return ParsedBackupPayload(
      schemaVersion: schemaVersion,
      exportedAt: map['exportedAt']?.toString() ?? '',
      settings: settings,
      searchHistory: history,
      account: account,
    );
  }

  static Future<bool> saveJsonToSystem({
    required String content,
    String fileName = 'doubanjiang_backup.json',
  }) async {
    final ok = await _shareChannel.invokeMethod<bool>('saveJsonFile', {
      'fileName': fileName,
      'content': content,
    });
    if (ok == true) {
      AppLogger.instance.info('Backup', '已导出本地备份: $fileName');
    }
    return ok == true;
  }

  static Future<String?> pickJsonFromSystem() async {
    return _shareChannel.invokeMethod<String>('pickJsonFile');
  }

  static Future<void> shareJsonFile({
    required String content,
    String fileName = 'doubanjiang_backup.json',
  }) async {
    final dir = await getTemporaryDirectory();
    final safeName = p.basename(fileName).trim().isEmpty
        ? 'doubanjiang_backup.json'
        : p.basename(fileName).trim();
    final file = File(p.join(dir.path, safeName));
    await file.writeAsString(content, flush: true);
    await _shareChannel.invokeMethod<bool>('shareFile', {
      'path': file.path,
      'mimeType': 'application/json',
      'title': '分享豆瓣酱备份文件',
    });
    AppLogger.instance.info('Backup', '已调起系统分享备份: $fileName');
  }
}

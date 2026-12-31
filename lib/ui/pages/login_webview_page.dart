import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../providers/app_providers.dart';

class LoginWebViewPage extends ConsumerStatefulWidget {
  const LoginWebViewPage({super.key});

  @override
  ConsumerState<LoginWebViewPage> createState() => _LoginWebViewPageState();
}

class _LoginWebViewPageState extends ConsumerState<LoginWebViewPage> {
  static const _loginUrl = 'https://accounts.douban.com/passport/login';
  bool _capturing = false;
  bool _completed = false;
  double _progress = 0;

  Future<String> _collectCookies() async {
    final cm = CookieManager.instance();
    final map = <String, String>{};
    for (final url in const [
      'https://www.douban.com',
      'https://m.douban.com',
      'https://movie.douban.com',
      'https://accounts.douban.com',
    ]) {
      final list = await cm.getCookies(url: WebUri(url));
      for (final c in list) {
        if (c.name.isNotEmpty && c.value != null) {
          map[c.name] = c.value.toString();
        }
      }
    }
    return map.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  Future<void> _tryCaptureLogin({bool manual = false}) async {
    if (_capturing || _completed) return;
    setState(() => _capturing = true);
    try {
      final cookieHeader = await _collectCookies();
      if (!cookieHeader.contains('dbcl2=')) {
        if (manual && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('暂未检测到豆瓣登录凭证，请完成登录后再试')),
          );
        }
        return;
      }
      final user = await ref.read(authProvider.notifier).signInWithCookies(cookieHeader);
      _completed = true;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('登录成功，欢迎回来 ${user.name}')),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (manual && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('读取登录状态失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Future<void> _openManualCookieDialog() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('手动导入 Cookie'),
        content: TextField(
          controller: ctrl,
          maxLines: 5,
          decoration: const InputDecoration(
            hintText: '粘贴包含 dbcl2=...; ck=... 的豆瓣 Cookie',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: DoubanColors.green),
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (ok == null || ok.isEmpty || !mounted) return;
    try {
      final user = await ref.read(authProvider.notifier).signInWithCookies(ok);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导入成功，欢迎 ${user.name}')),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('登录豆瓣', style: TextStyle(fontSize: 16)),
        actions: [
          TextButton(
            onPressed: _openManualCookieDialog,
            child: const Text('导入Cookie'),
          ),
          TextButton(
            onPressed: _capturing ? null : () => _tryCaptureLogin(manual: true),
            child: const Text(
              '已完成',
              style: TextStyle(
                color: DoubanColors.green,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
        bottom: _progress < 1.0
            ? PreferredSize(
                preferredSize: const Size.fromHeight(2),
                child: LinearProgressIndicator(
                  value: _progress,
                  color: DoubanColors.green,
                  minHeight: 2,
                ),
              )
            : null,
      ),
      body: InAppWebView(
        initialUrlRequest: URLRequest(url: WebUri(_loginUrl)),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          domStorageEnabled: true,
          thirdPartyCookiesEnabled: true,
        ),
        onProgressChanged: (_, p) {
          if (mounted) setState(() => _progress = p / 100.0);
        },
        onLoadStop: (_, url) {
          final host = url?.host.toLowerCase() ?? '';
          final path = url?.path ?? '';
          final isDouban = host == 'douban.com' || host.endsWith('.douban.com');
          if (isDouban && !path.contains('passport/login')) {
            _tryCaptureLogin();
          }
        },
        onUpdateVisitedHistory: (_, url, __) {
          final host = url?.host.toLowerCase() ?? '';
          final path = url?.path ?? '';
          final isDouban = host == 'douban.com' || host.endsWith('.douban.com');
          if (isDouban && !path.contains('passport/login')) {
            _tryCaptureLogin();
          }
        },
      ),
    );
  }
}

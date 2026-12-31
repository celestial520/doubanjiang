import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/scroll_behavior.dart';
import 'core/theme.dart';
import 'providers/app_providers.dart';
import 'providers/user_interests_provider.dart';
import 'ui/pages/home_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache.maximumSizeBytes = 120 << 20;

  SharedPreferences? prefs;
  try {
    prefs = await SharedPreferences.getInstance();
  } catch (_) {}

  runApp(
    ProviderScope(
      overrides: [
        if (prefs != null) sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: const DoubanJiangApp(),
    ),
  );
}

class DoubanJiangApp extends ConsumerWidget {
  const DoubanJiangApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    // Warm up auth & settings notifiers so DoubanApi gets route + cookies
    // before the first tab fires any network call.
    ref.watch(authProvider);
    ref.watch(userInterestsProvider);
    return MaterialApp(
      title: '豆瓣酱',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: DoubanTheme.light(),
      darkTheme: DoubanTheme.dark(),
      scrollBehavior: const AppBouncingScrollBehavior(),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [
        Locale('zh', 'CN'),
        Locale('en', 'US'),
      ],
      home: const HomeShell(),
    );
  }
}

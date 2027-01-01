import 'package:doubanjiang/models/douban_models.dart';
import 'package:doubanjiang/providers/app_providers.dart';
import 'package:doubanjiang/services/app_settings.dart';
import 'package:doubanjiang/services/douban_api.dart';
import 'package:doubanjiang/ui/pages/collection_detail_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CollectionFakeApi extends DoubanApi {
  @override
  Future<CollectionPageResult> fetchCollection(
    String collectionId, {
    int start = 0,
    int count = 20,
    bool forceRefresh = false,
  }) async {
    return const CollectionPageResult(
      total: 1,
      items: [
        SubjectItem(
          id: '36000010',
          type: 'tv',
          title: '梦响年代',
          rating: 9.0,
          cardSubtitle: '2026 / 韩国 / 剧情',
        ),
      ],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AppSettings persists and restores collectionGridMode', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    expect(AppSettings.loadSync(prefs).collectionGridMode, isFalse);

    const updated = AppSettings(collectionGridMode: true);
    await updated.save();

    final reloaded = await AppSettings.load();
    expect(reloaded.collectionGridMode, isTrue);
  });

  testWidgets(
      'CollectionDetailPage persists grid/list layout across page recreations',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final api = _CollectionFakeApi();

    Widget buildApp() => ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            doubanApiProvider.overrideWithValue(api),
          ],
          child: const MaterialApp(
            home: CollectionDetailPage(
              collectionId: 'tv_hot',
              title: '热播新剧 · 热门',
            ),
          ),
        );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    // Default is list view -> button shows grid icon to switch to poster grid.
    expect(find.byIcon(Icons.grid_view_rounded), findsOneWidget);
    expect(find.byIcon(Icons.view_list_rounded), findsNothing);

    // Tap to switch to grid mode.
    await tester.tap(find.byIcon(Icons.grid_view_rounded));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.view_list_rounded), findsOneWidget);
    expect(AppSettings.loadSync(prefs).collectionGridMode, isTrue);

    // Unmount and recreate a fresh ProviderScope + CollectionDetailPage (simulating reopen/restart).
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    // Layout remains grid mode!
    expect(find.byIcon(Icons.view_list_rounded), findsOneWidget);
    expect(find.byIcon(Icons.grid_view_rounded), findsNothing);
  });
}

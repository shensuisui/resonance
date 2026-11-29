/// 底部停靠区方案的持久化与三方案渲染测试。
///
/// 持久化：使用 core 的内存数据库 InMemoryDatabaseProvider，验证默认值、
/// setStyle 写入 settings.dock_style、启动时恢复、脏数据回退。
/// 渲染：三方案的真实预览组件都应能挂载且无异常。
import 'package:core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uiv2/uiv2.dart';

/// 多泵几次微任务，等 Notifier 里的异步 load 落定。
Future<void> _pumpMicrotasks() async {
  for (var i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late InMemoryDatabaseProvider db;

  setUp(() {
    db = InMemoryDatabaseProvider();
  });

  ProviderContainer newContainer() => ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );

  group('dockStyleProvider 持久化', () {
    test('默认经典；setStyle 更新状态并写入 dock_style', () async {
      final c = newContainer();
      addTearDown(c.dispose);

      expect(c.read(dockStyleProvider), UiV2DockStyle.classic);
      // 首次 build 会异步 load 一次，先等它落定，避免覆盖 setStyle 结果。
      await _pumpMicrotasks();
      await c.read(dockStyleProvider.notifier).setStyle(UiV2DockStyle.mini);

      expect(c.read(dockStyleProvider), UiV2DockStyle.mini);
      expect(await db.settingsDao.get(DockStyleNotifier.key), 'mini');
    });

    test('启动时从 settings 恢复已保存方案', () async {
      await db.settingsDao.set(DockStyleNotifier.key, 'capsule');
      final c = newContainer();
      addTearDown(c.dispose);

      c.read(dockStyleProvider);
      await _pumpMicrotasks();

      expect(c.read(dockStyleProvider), UiV2DockStyle.capsule);
    });

    test('脏数据回退经典', () async {
      await db.settingsDao.set(DockStyleNotifier.key, 'bogus');
      final c = newContainer();
      addTearDown(c.dispose);

      c.read(dockStyleProvider);
      await _pumpMicrotasks();

      expect(c.read(dockStyleProvider), UiV2DockStyle.classic);
    });
  });

  group('三方案真实预览渲染', () {
    for (final style in UiV2DockStyle.values) {
      testWidgets('${style.storageValue} 预览可挂载且无异常', (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(InMemoryDatabaseProvider()),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: UiV2DesignTheme.dark(),
              home: UiV2Scope(
                child: Scaffold(
                  body: SingleChildScrollView(
                    child: UiV2DockPreview(style: style),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 60));
        expect(tester.takeException(), isNull);
        expect(find.byType(UiV2DockPreview), findsOneWidget);
      });
    }
  });
}

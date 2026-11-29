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

  ProviderContainer newContainer() =>
      ProviderContainer(overrides: [appDatabaseProvider.overrideWithValue(db)]);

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

  group('预览自适应缩放（回归）', () {
    // 背景：预览框高度固定 176，三种方案的自然高度不同（经典通栏最高）。
    // 旧实现用固定 Transform.scale(0.8)，经典方案在真机上会超出 12px，
    // 调试模式画出黄黑溢出条（真机截图见 .dsh/tmp/dock_fix_*.png）。
    // 注意：测试环境里字体是 Ahem，复现不出那 12px，故这里按「结构」约束：
    // 预览必须用 FittedBox(scaleDown, bottomCenter) 自适应，不能再退回固定缩放。
    for (final style in UiV2DockStyle.values) {
      testWidgets('${style.storageValue} 预览用 FittedBox 等比缩放且高度 176', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.625;
        addTearDown(tester.view.reset);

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
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: UiV2DockPreview(style: style),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 60));

        expect(tester.takeException(), isNull);
        // 预览框高度固定 176
        expect(tester.getSize(find.byType(UiV2DockPreview)).height, 176);
        // 内部必须有一个 scaleDown + bottomCenter 的 FittedBox（自适应缩放，不越界）
        expect(
          find.descendant(
            of: find.byType(UiV2DockPreview),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is FittedBox &&
                  w.fit == BoxFit.scaleDown &&
                  w.alignment == Alignment.bottomCenter,
            ),
          ),
          findsOneWidget,
        );
      });
    }
  });

  group('预览与外壳播放条共存（回归）', () {
    // 背景：预览如果渲染「非 clone」播放条，会和外壳那颗争用同一个 static
    // GlobalKey（UiV2CapsulePlayerBar.barKey / UiV2MiniPlayerBar.barKey）。
    // GlobalKey 被后来者搬走后，外壳那条在二级页就凭空消失，退回一级页才回来。
    // 这里把「真实条 + 预览」放进同一棵树，等价于设置页叠在外壳 dock 上。
    final cases = <(UiV2DockStyle, Type, Widget Function())>[
      (
        UiV2DockStyle.capsule,
        UiV2CapsulePlayerBar,
        () => const UiV2CapsulePlayerBar(wide: false, tablet: false),
      ),
      (
        UiV2DockStyle.mini,
        UiV2MiniPlayerBar,
        () => const UiV2MiniPlayerBar(wide: false, tablet: false),
      ),
    ];
    for (final c in cases) {
      testWidgets('${c.$1.storageValue} 预览与真实播放条同树不冲突', (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.625;
        addTearDown(tester.view.reset);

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
                    child: Column(
                      children: [c.$3(), UiV2DockPreview(style: c.$1)],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 60));

        // 没有 GlobalKey 冲突异常
        expect(tester.takeException(), isNull);
        // 真实条与预览条都在（各一颗）
        expect(find.byType(c.$2), findsNWidgets(2));
      });
    }
  });
}

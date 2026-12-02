/// 迷你唱片方案的底部布局回归测试。
///
/// 锁定三件事（用户六条缺陷中的 ④⑤⑥）：
///   * 迷你播放条四角统一 22.5；
///   * 纯文字 Tab 通栏到屏边、直角、不透明 t.surface、贴底并含底部安全区、
///     与播放条之间无间距；
///   * 底部留白：一级页（含 Tab）播放条贴 Tab，二级页（无 Tab）播放条只留安全区。
library;

import 'package:core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:uiv2/src/components/dock/bottom_dock.dart';
import 'package:uiv2/src/components/dock/dock_style.dart';
import 'package:uiv2/src/components/dock/player_bar_capsule.dart';
import 'package:uiv2/src/components/dock/player_bar_mini.dart';
import 'package:uiv2/src/components/dock/tab_bar_capsule.dart';
import 'package:uiv2/src/components/dock/tab_bar_text.dart';
import 'package:uiv2/src/design/theme.dart';
import 'package:uiv2/src/providers/providers.dart';

/// 空播放器：只构建界面，不触发真实音频或平台通道。
class _FakePlayer implements Player {
  @override
  Stream<PlayerState> get stateStream => const Stream.empty();
  @override
  Stream<int> get positionStream => const Stream.empty();
  @override
  Stream<int> get durationStream => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// 空缓存：外壳初始化需要 AudioCache，但不访问磁盘。
class _FakeCache implements AudioCache {
  @override
  Future<void> init() async {}
  @override
  Set<String> get cachedKeys => const {};
  @override
  bool isCached(String songKey) => false;
  @override
  String? localUrlFor(String songKey) => null;
  @override
  Future<String?> downloadedUrlFor(Song song) async => null;
  @override
  Future<void> cacheAfterPlay(
    Song song,
    String url, {
    Map<String, String>? headers,
  }) async {}
  @override
  Future<int> sizeOnDisk() async => 0;
  @override
  Future<void> clear() async {}
  @override
  Stream<void> get changes => const Stream.empty();
}

/// 宿主：注入 24px 底部手势安全区，与真机一致。
Widget _host(Widget child, List<Override> overrides) => ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: UiV2DesignTheme.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(padding: const EdgeInsets.only(bottom: 24)),
          child: child == null ? const SizedBox() : UiV2Scope(child: child),
        ),
        home: Scaffold(
          body: Align(alignment: Alignment.bottomCenter, child: child),
        ),
      ),
    );

List<Override> _overrides(InMemoryDatabaseProvider db) => [
      appDatabaseProvider.overrideWithValue(db),
      playerProvider.overrideWithValue(_FakePlayer()),
      audioCacheProvider.overrideWithValue(_FakeCache()),
      sourceManagerProvider.overrideWithValue(SourceManager()),
    ];

void main() {
  testWidgets('迷你播放条四角统一 22.5', (tester) async {
    tester.view.physicalSize = const Size(444, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = InMemoryDatabaseProvider();
    await db.initialize();
    await tester.pumpWidget(_host(
      const UiV2BottomDock(
        style: UiV2DockStyle.mini,
        wide: false,
        tablet: false,
        showTab: true,
      ),
      _overrides(db),
    ));
    await tester.pump();

    final bar = tester.widget<UiV2MiniPlayerBar>(
      find.byType(UiV2MiniPlayerBar),
    );
    final container = tester.widget<Container>(
      find.descendant(of: find.byWidget(bar), matching: find.byType(Container)).first,
    );
    final decoration = container.decoration as BoxDecoration;
    expect(decoration.borderRadius, BorderRadius.circular(22.5));
    // 对齐参考图：播放条无描边，且背景为不透明（配合底部蒙层遮住列表内容）。
    expect(decoration.border, isNull);
    expect(decoration.color?.a, 1.0);

    // 文字滚动区与播放按钮之间留有 12 的间距，避免长标题贴到按钮上。
    final gap = tester.widgetList<SizedBox>(find.descendant(
      of: find.byWidget(bar),
      matching: find.byType(SizedBox),
    )).where((s) => s.width == 12);
    expect(gap.length, 1);

    // 底部蒙层：迷你方案在播放条顶边以上有 32 的渐隐层。
    final scrim = tester
        .widgetList<CustomPaint>(find.descendant(
          of: find.byType(UiV2BottomDock),
          matching: find.byType(CustomPaint),
        ))
        .where((p) => p.painter.runtimeType.toString().contains('DockScrimPainter'));
    expect(scrim.length, 1);
    expect((scrim.first.painter as dynamic).fadeHeight, 32);
  });

  testWidgets('迷你文字 Tab 通栏贴底、不透明、与条无间距', (tester) async {
    tester.view.physicalSize = const Size(444, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = InMemoryDatabaseProvider();
    await db.initialize();
    await tester.pumpWidget(_host(
      const UiV2BottomDock(
        style: UiV2DockStyle.mini,
        wide: false,
        tablet: false,
        showTab: true,
      ),
      _overrides(db),
    ));
    await tester.pump();

    // 外层不透明容器：颜色为 t.surface，底部补足 24 安全区。
    final shellFinder = find.ancestor(
      of: find.byType(UiV2TextTabBar),
      matching: find.byWidgetPredicate(
        (w) => w is Container && w.color != null,
      ),
    );
    expect(shellFinder, findsOneWidget);
    final shell = tester.widget<Container>(shellFinder);
    expect(shell.padding, const EdgeInsets.only(bottom: 24));

    // 通栏到屏边：Tab 文本区宽度等于屏宽（左右无留白）。
    final tabRect = tester.getRect(find.byType(UiV2TextTabBar));
    expect(tabRect.left, 0);
    expect(tabRect.width, 444);

    // 贴底含安全区：Tab 文本区下方正好 24px 到屏底。
    expect(tabRect.bottom, 900 - 24);

    // 与播放条无间距：播放条底部即 Tab 顶部。
    final barRect = tester.getRect(find.byType(UiV2MiniPlayerBar));
    expect(barRect.bottom, tabRect.top);
  });

  testWidgets('迷你二级页（无 Tab）播放条只留安全区', (tester) async {
    tester.view.physicalSize = const Size(444, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = InMemoryDatabaseProvider();
    await db.initialize();
    await tester.pumpWidget(_host(
      const UiV2BottomDock(
        style: UiV2DockStyle.mini,
        wide: false,
        tablet: false,
        showTab: false,
      ),
      _overrides(db),
    ));
    await tester.pump();

    final barRect = tester.getRect(find.byType(UiV2MiniPlayerBar));
    expect(barRect.bottom, 900 - 24);
    expect(find.byType(UiV2TextTabBar), findsNothing);
  });

  testWidgets('胶囊方案底部留白：一级页 6、二级页 0（均叠安全区）', (tester) async {
    tester.view.physicalSize = const Size(444, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = InMemoryDatabaseProvider();
    await db.initialize();
    await tester.pumpWidget(_host(
      const UiV2BottomDock(
        style: UiV2DockStyle.capsule,
        wide: false,
        tablet: false,
        showTab: true,
      ),
      _overrides(db),
    ));
    await tester.pump();
    final tabRect = tester.getRect(find.byType(UiV2CapsuleTabBar));
    expect(tabRect.bottom, 900 - 24 - 6);

    await tester.pumpWidget(_host(
      const UiV2BottomDock(
        style: UiV2DockStyle.capsule,
        wide: false,
        tablet: false,
        showTab: false,
      ),
      _overrides(db),
    ));
    await tester.pump();
    final barRect = tester.getRect(find.byType(UiV2CapsulePlayerBar));
    expect(barRect.bottom, 900 - 24);
  });
}

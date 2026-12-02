/// 系统返回键行为回归测试（Issue #5 第 3 条）
///
/// 现场：安卓上一级页按返回键直接把 App 退掉了；沉浸播放页开着按返回也是退出。
/// 现在系统返回在外壳（UiV2AppShell 的 PopScope）统一接管：
///   * 二级页：由分支 Navigator 正常出栈（返回上一页）；
///   * 移动端二级一级页（liked/local）：退到上一级（与顶栏返回键同路径）；
///   * 一级页：第一按只提示「再按一次返回键退出」，两秒内再按才真正退出；
///   * 沉浸播放页开着：先收起播放页。
///
/// 系统返回在测试里用 `tester.binding.handlePopRoute()` 触发 —— 与安卓返回键
/// 走同一条 WidgetsBinding 分发路径（Router → GoRouterDelegate.popRoute）。
/// 退出动作走 SystemNavigator 的平台通道，这里 mock 住通道记录是否真的调了退出。
library;

import 'package:core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:uiv2/src/app_router.dart';
import 'package:uiv2/src/components/now_playing.dart';
import 'package:uiv2/src/design/theme.dart';
import 'package:uiv2/src/pages/profile_page.dart';
import 'package:uiv2/src/pages/settings_page.dart';
import 'package:uiv2/src/components/shell_parts.dart';
import 'package:uiv2/src/components/now_playing_flow.dart';
import 'package:uiv2/src/pages/liked_page.dart';
import 'package:uiv2/src/pages/local_page.dart';
import 'package:uiv2/src/route/card_page.dart';
import 'package:uiv2/src/route/root_page.dart';
import 'package:uiv2/src/providers/providers.dart';
import 'package:uiv2/src/router.dart';

/// 假播放缓存（与 route_keepalive_test 同一套假件）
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

/// 假播放器
class _FakePlayer implements Player {
  @override
  Stream<PlayerState> get stateStream => const Stream.empty();
  @override
  Stream<int> get positionStream => const Stream.empty();
  @override
  Stream<int> get durationStream => const Stream.empty();
  @override
  PlayerState get currentState => PlayerState.idle;
  @override
  int get currentPosition => 0;
  @override
  int get currentDuration => 0;
  @override
  double get volume => 1;
  @override
  PlayMode get playMode => PlayMode.listLoop;
  @override
  set playMode(PlayMode mode) {}
  @override
  List<Song> get queue => const [];
  @override
  int get currentIndex => -1;
  @override
  void setQueue(List<Song> songs) {}
  @override
  Future<void> play(Song song) async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> next() async {}
  @override
  Future<void> previous() async {}
  @override
  Future<void> jumpToIndex(int index) async {}
  @override
  Future<void> prepareAt(
    int index, {
    Duration position = Duration.zero,
  }) async {}
  @override
  Future<void> dispose() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('假播放器未实现该成员');
}

void main() {
  late ProviderContainer container;
  // SystemNavigator.pop 是否真的被调用（= App 真的被退出了）
  var systemExitRequested = false;

  setUp(() async {
    systemExitRequested = false;
    final db = InMemoryDatabaseProvider();
    await db.initialize();
    container = ProviderContainer(
      overrides: <Override>[
        appDatabaseProvider.overrideWithValue(db),
        playerProvider.overrideWithValue(_FakePlayer()),
        sourceManagerProvider.overrideWithValue(SourceManager()),
        audioCacheProvider.overrideWithValue(_FakeCache()),
        recentPlaysServiceProvider.overrideWithValue(
          RecentPlaysService(db.recentPlaysDao),
        ),
      ],
    );
    // mock 平台通道：SystemNavigator.pop 在测试里不会真的退出，
    // 只记录调用，供断言「按两次才退出 / 播放页开启时不退出」
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'SystemNavigator.pop') systemExitRequested = true;
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    container.dispose();
  });

  Future<void> pumpApp(WidgetTester tester, {double width = 444}) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: container.read(appRouterProvider),
          theme: UiV2DesignTheme.dark(),
          builder: (context, c) =>
              c == null ? const SizedBox() : UiV2Scope(child: c),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('顶栏下沉：手机有顶栏且隐藏重复标题，宽屏无顶栏', (tester) async {
    await pumpApp(tester);
    container.read(navProvider.notifier).go('settings');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byType(UiV2TopBar), findsOneWidget);
    // 标题策略：顶栏显示标题，PageHead 大标题在手机端隐藏
    expect(
      find.descendant(of: find.byType(UiV2TopBar), matching: find.text('设置')),
      findsOneWidget,
    );
    expect(find.text('设置'), findsOneWidget);

    await pumpApp(tester, width: 900);
    container.read(navProvider.notifier).go('settings');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byType(UiV2TopBar), findsNothing);
    expect(find.text('设置'), findsOneWidget);
  });

  testWidgets('liked/local：手机是卡片二级页，宽屏仍是分支根', (tester) async {
    await pumpApp(tester);
    container.read(navProvider.notifier).go('liked');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(ModalRoute.of(tester.element(find.byType(LikedPage))), isA<CardPageRoute<void>>());
    container.read(navProvider.notifier).go('local');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(ModalRoute.of(tester.element(find.byType(LocalPage))), isA<CardPageRoute<void>>());

    await pumpApp(tester, width: 900);
    container.read(navProvider.notifier).go('liked');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(ModalRoute.of(tester.element(find.byType(LikedPage))), isA<RootPageRoute<void>>());
  });

  testWidgets('push 转场中：离场页顶栏保持自己的标题/返回键，不被目标页污染',
      (tester) async {
    await pumpApp(tester);
    container.read(navProvider.notifier).go('profile');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    // 进入设置页后只 pump 到转场中间：旧 profile 页还在树上
    container.read(navProvider.notifier).go('settings');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    final profileBar = tester
        .widgetList<UiV2TopBar>(find.byType(UiV2TopBar))
        .where((b) => b.title == '我的')
        .toList();
    expect(profileBar, isNotEmpty, reason: '转场中旧页顶栏应仍存在');
    expect(profileBar.every((b) => b.showBack == false), isTrue,
        reason: '我的是一级页，转场中不能冒出返回键');
  });

  testWidgets('播放页进度打开时底部 Tab 随进度下移', (tester) async {
    await pumpApp(tester);
    final flow = container.read(nowPlayingFlowProvider);
    flow.setValue(0.5);
    await tester.pump();
    final translations = tester
        .widgetList<Transform>(find.ancestor(
          of: find.byType(UiV2TabBar),
          matching: find.byType(Transform),
        ))
        .map((w) => w.transform.getTranslation().y)
        .where((y) => y > 0)
        .toList();
    expect(translations, isNotEmpty,
        reason: '播放页进度 0.5 时 Tab 应有正向 y 位移');
    flow.setValue(0);
  });

  testWidgets('播放页从全开第一次下拉：手势不能被重建中断', (tester) async {
    await pumpApp(tester);
    container.read(nowPlayingProvider.notifier).open();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final flow = container.read(nowPlayingFlowProvider);
    flow.setValue(1);
    await tester.pump();

    final screen = find.byType(UiV2NowPlayingScreen);
    expect(screen, findsOneWidget);
    final gesture = await tester.startGesture(tester.getCenter(screen));
    for (var i = 0; i < 4; i++) {
      await gesture.moveBy(const Offset(0, 80));
      await tester.pump();
    }
    expect(flow.value, lessThan(0.99),
        reason: '第一次拖动所有 move 都应生效，不能被 Stack 子节点重建打断');
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('播放页背景模糊被裁到卡片上方，底部 Tab 不参与', (tester) async {
    await pumpApp(tester);
    final flow = container.read(nowPlayingFlowProvider);
    flow.setValue(0.2);
    await tester.pump();
    final bg = find.byKey(const ValueKey('np_background'));
    expect(bg, findsOneWidget);
    expect(
      find.descendant(of: bg, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: bg, matching: find.byType(ClipRect)),
      findsOneWidget,
      reason: 'BackdropFilter 必须被 ClipRect 裁切，否则会糊到底部 Tab',
    );
    flow.setValue(0);
  });

  testWidgets('一级页按返回：第一次只提示，两秒内第二次才退出', (tester) async {
    await pumpApp(tester);

    // 第一次系统返回：App 不能退，给「再按一次」提示
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('再按一次返回键退出'), findsOneWidget, reason: '第一次返回应该提示而不是直接退出');
    expect(systemExitRequested, isFalse, reason: '第一次返回不能退出 App');

    // 两秒内第二次系统返回：真的退出（SystemNavigator.pop 被调用）
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 400));
    expect(systemExitRequested, isTrue, reason: '两秒内第二次返回才退出');

    // 消化提示条的 2.2s 自动消失定时器：pumpAndSettle 不会为「仅 pending 的
    // Timer」推进时钟（它不排帧），必须显式 pump 越过去
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('页面切走后，上一轮「再按一次退出」的计时作废', (tester) async {
    await pumpApp(tester);

    // 首页按一次返回：只提示，记下时间
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('再按一次返回键退出'), findsOneWidget);

    // 切到搜索页再回首页（导航变化必须重置计时）
    container.read(navProvider.notifier).go('search');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    container.read(navProvider.notifier).go('home');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 此时再按返回：应重新提示而不是被当成「两秒内第二次」直接退出
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 400));
    expect(systemExitRequested, isFalse,
        reason: '页面切走后不能沿用上一轮计时直接退出');

    // 消化提示条定时器
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('二级页按返回：出栈回上一页，不触发退出', (tester) async {
    await pumpApp(tester);

    container.read(navProvider.notifier).go('settings');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(SettingsPage), findsOneWidget);

    // 系统返回：出栈二级页，回到「我的」
    await tester.binding.handlePopRoute();
    await tester.pump();
    // 卡片 pop 弹簧约 449ms；此前 isDone(0) 缺陷让 pop 瞬间完成，
    // 旧断言 400ms 掩盖了真实时长。这里等到 600ms 再断言。
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      container.read(navProvider).current.name,
      'profile',
      reason: '二级页系统返回应回上一页',
    );
    expect(find.byType(SettingsPage), findsNothing);
    expect(systemExitRequested, isFalse, reason: '出栈二级页不能退出 App');
  });

  testWidgets('移动端 liked（二级页）系统返回：出栈到所属栏目', (tester) async {
    await pumpApp(tester);

    container.read(navProvider.notifier).go('liked');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(container.read(navProvider).current.name, 'liked');

    // liked 现在是 profile 下的二级页：系统返回由 Navigator 默认出栈到 profile；
    // 顶栏返回仍走混合历史（见下方断言）
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      container.read(navProvider).current.name,
      'profile',
      reason: '二级页系统返回先出栈到所属栏目（顶栏返回才走混合历史）',
    );
    // 顶栏/页内返回按钮：走 NavNotifier.back → 来路 home
    container.read(navProvider.notifier).go('home');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    container.read(navProvider.notifier).go('liked');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    container.read(navProvider.notifier).back();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(container.read(navProvider).current.name, 'home',
        reason: '顶栏返回应回到来路页');
    expect(systemExitRequested, isFalse);
  });

  testWidgets('沉浸播放页开着按返回：先收起播放页，不退出', (tester) async {
    await pumpApp(tester);

    container.read(nowPlayingProvider.notifier).open();
    // 覆盖层的展开动画由 postFrame 回调驱动，用 pumpAndSettle 等它完整打开
    await tester.pumpAndSettle();
    expect(find.byType(UiV2NowPlayingScreen), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(container.read(nowPlayingProvider), isFalse, reason: '返回键应先收起沉浸播放页');
    expect(find.byType(UiV2NowPlayingScreen), findsNothing);
    expect(systemExitRequested, isFalse, reason: '收起播放页不能退出 App');
    expect(
      container.read(navProvider).current.name,
      'home',
      reason: '收起播放页不改导航位置',
    );
  });
}

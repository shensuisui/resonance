/// 卡片转场位移层测试：
/// 1) 被覆盖页（secondary=0.5）应左移 30% 宽 × 0.5；
/// 2) 自身推入 animation=0.25 时应位于右侧 75% 宽；
/// 3) 一级页 RootPageRoute 自身不推入（secondary=0 时原位），
///    但被覆盖（secondary=0.5）时同样左移 30% 宽 × 0.5。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uiv2/src/route/card_page.dart';
import 'package:uiv2/src/route/card_transition.dart';
import 'package:uiv2/src/route/root_page.dart';

/// 400×600 画布居中摆放（默认测试窗口 800×600）
Widget _host(Widget child) => Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(width: 400, height: 600, child: child),
      ),
    );

void main() {
  testWidgets('被覆盖页按 secondary 左移 30% 宽', (tester) async {
    final secondary = AnimationController(vsync: tester, value: 0.5);
    final overdrag = ValueNotifier<double>(0);
    addTearDown(secondary.dispose);
    addTearDown(overdrag.dispose);

    await tester.pumpWidget(_host(UiV2CardTransition(
      animation: const AlwaysStoppedAnimation<double>(1),
      secondaryAnimation: secondary,
      overdrag: overdrag,
      radius: BorderRadius.zero,
      devicePixelRatio: 1,
      child: const Center(child: Text('A')),
    )));

    // 400 宽居中：基准中心 400；被覆盖 50% → 左移 0.3 * 400 * 0.5 = 60
    expect(tester.getCenter(find.text('A')).dx, closeTo(340, 0.01));
  });

  testWidgets('自身推入按 animation 从右侧滑入', (tester) async {
    final animation = AnimationController(vsync: tester, value: 0.25);
    final secondary = AnimationController(vsync: tester, value: 0);
    final overdrag = ValueNotifier<double>(0);
    addTearDown(animation.dispose);
    addTearDown(secondary.dispose);
    addTearDown(overdrag.dispose);

    await tester.pumpWidget(_host(UiV2CardTransition(
      animation: animation,
      secondaryAnimation: secondary,
      overdrag: overdrag,
      radius: BorderRadius.zero,
      devicePixelRatio: 1,
      child: const Center(child: Text('B')),
    )));

    // 未完成 25% → 右移 (1 - 0.25) * 400 = 300；中心 400 + 300 = 700
    expect(tester.getCenter(find.text('B')).dx, closeTo(700, 0.01));
  });

  testWidgets('RootPageRoute：自身不动、被覆盖时左移 30%', (tester) async {
    final route = RootPageRoute<void>(builder: (_) => const SizedBox());

    Future<void> pumpWith(double secondaryValue) => tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (ctx) => _host(route.buildTransitions(
                ctx,
                const AlwaysStoppedAnimation<double>(1),
                AlwaysStoppedAnimation<double>(secondaryValue),
                const Center(child: Text('A')),
              )),
            ),
          ),
        );

    // 未被覆盖：一级页自身不做推入位移，原位（中心 400）
    await pumpWith(0);
    expect(tester.getCenter(find.text('A')).dx, closeTo(400, 0.01));

    // 被覆盖 50%：左移 30% * 400 * 0.5 = 60，中心 340
    await pumpWith(0.5);
    expect(tester.getCenter(find.text('A')).dx, closeTo(340, 0.01));
  });

  testWidgets('真实路由：RootPageRoute 被推入时 A 左移 30%、B 同时滑入', (tester) async {
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navKey,
      onGenerateRoute: (_) => RootPageRoute<void>(
        settings: const RouteSettings(name: '/'),
        builder: (_) => const Scaffold(
          body: Center(child: Text('A', textDirection: TextDirection.ltr)),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final a0 = tester.getTopLeft(find.text('A', skipOffstage: false));

    navKey.currentState!.push(CardPageRoute<void>(
      builder: (_) => const Scaffold(
        body: Center(child: Text('B', textDirection: TextDirection.ltr)),
      ),
    ));

    // 转场中 A 必须随 secondaryAnimation 连续左移；B 从右侧滑入
    var sawMidShift = false;
    var sawBslide = false;
    double? prevB;
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      final a = tester.getTopLeft(find.text('A', skipOffstage: false));
      final b = tester.getTopLeft(find.text('B', skipOffstage: false));
      if (a.dx < a0.dx - 20) sawMidShift = true;
      if (prevB != null && b.dx < prevB) sawBslide = true;
      prevB = b.dx;
    }
    final aEnd = tester.getTopLeft(find.text('A', skipOffstage: false));
    final bEnd = tester.getTopLeft(find.text('B', skipOffstage: false));
    expect(sawMidShift, isTrue, reason: 'A 应有中间帧左移，而不是一步跳变');
    expect(sawBslide, isTrue, reason: 'B 应连续滑入，而不是一步跳变');
    // 默认测试窗口宽 800：被覆盖页最终左移 0.3 * 800 = 240
    expect(a0.dx - aEnd.dx, closeTo(240, 2));
    // B 最终回到原位（中心区域）
    expect(bEnd.dx, closeTo(393.2, 2));
  });

}

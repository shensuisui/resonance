/// 播放页手势 flow：拖动进度与松手判定
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:uiv2/src/components/now_playing_flow.dart';

void main() {
  testWidgets('拖拽跟手：上滑增加进度、下滑减少，松手可撤回', (tester) async {
    final flow = NowPlayingFlow();
    flow.attach(const TestVSync());
    addTearDown(flow.dispose);

    flow.beginDrag();
    flow.dragBy(-110, 550); // 上滑 110 / 行程 550 = 20%
    expect(flow.value, closeTo(0.2, 1e-6));
    flow.dragBy(55, 550); // 再下滑 55 → 10%
    expect(flow.value, closeTo(0.1, 1e-6));

    // 位移不足但速度大：快速上扫也算展开
    expect(flow.endDrag(-700), isTrue);
    flow.setValue(0);
    // 反向：大于半屏但慢速下滑 → 收起
    flow.beginDrag();
    flow.dragBy(-300, 550); // ~55%
    expect(flow.endDrag(200), isTrue);
    flow.setValue(0);
    flow.beginDrag();
    flow.dragBy(-100, 550); // ~18%
    expect(flow.endDrag(0), isFalse);
    flow.setValue(0);
    await tester.pump();
  });

  testWidgets('从播放页正常下拉就关闭，不需要拉过半屏', (tester) async {
    final flow = NowPlayingFlow();
    flow.attach(const TestVSync());
    addTearDown(flow.dispose);
    flow.setValue(1);
    flow.beginDrag();
    flow.dragBy(150, 500); // 30% 行程
    expect(flow.value, closeTo(0.7, 1e-6));
    expect(flow.endDrag(0, fromPage: true), isFalse,
        reason: '30% 下拉应关闭，而不是像打开模式那样按 50% 判定');
    flow.setValue(0);
    await tester.pump();
  });

  testWidgets('方向状态：open/close 与拖拽方向都会更新 closing', (tester) async {
    final flow = NowPlayingFlow();
    flow.attach(const TestVSync());
    addTearDown(flow.dispose);

    // 蒙层靠这个方向值在「展开曲线 / 收起曲线」之间选，错了一侧就白改。
    expect(flow.closing, isFalse, reason: '初始按展开方向');
    flow.beginDrag();
    flow.dragBy(-100, 550);
    expect(flow.closing, isFalse, reason: '手指上滑 = 展开方向');
    flow.dragBy(60, 550);
    expect(flow.closing, isTrue, reason: '手指下滑 = 收起方向');
    flow.open();
    expect(flow.closing, isFalse, reason: 'open() 置展开方向');
    flow.close();
    expect(flow.closing, isTrue, reason: 'close() 置收起方向');
    // 收尾：直接写值会停掉动画，否则测试结束时 ticker 还在跑会报错。
    flow.setValue(0);
    await tester.pump();
  });
}
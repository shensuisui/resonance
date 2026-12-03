/// 沉浸播放页的展开/收起进度（点击、上滑、下滑共用同一进度，可撤回）
library;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../design/tokens.dart';

/// 播放页展开控制器：0=收起（播放条），1=全屏
class NowPlayingFlow extends ChangeNotifier {
  AnimationController? _controller;
  Rect? barRect;

  /// 是否正在拖拽（拖拽期间不要让外部布尔状态把进度弹回）
  bool dragging = false;

  /// 当前运动方向：true = 正在收起。
  ///
  /// 蒙层据此在「展开曲线 / 收起曲线」之间选峰值（收起更弱、更早淡出），
  /// 只影响强度口径，不影响进度本身。
  bool _closing = false;

  double _dragStart = 0;
  double _dragOffset = 0;

  /// 挂载 ticker（由 Overlay 在 initState 调用）
  void attach(TickerProvider vsync) {
    _controller ??= AnimationController(vsync: vsync, duration: UiV2Motion.d3)
      ..addListener(notifyListeners);
  }

  /// 当前进度 0..1
  double get value => _controller?.value ?? 0;

  /// 是否已展开
  bool get isOpen => value > 0.5;

  /// 是否正朝收起方向运动（供蒙层选更弱的那条曲线）
  bool get closing => _closing;

  /// 展开（velocity 为控制器单位/秒，可由手势速度换算）
  void open({double velocity = 0}) {
    _closing = false;
    _animateTo(1, velocity: velocity);
  }

  /// 收起
  void close({double velocity = 0}) {
    _closing = true;
    _animateTo(0, velocity: velocity);
  }

  void _animateTo(double target, {double velocity = 0}) {
    final c = _controller;
    if (c == null) return;
    if (velocity.abs() > 0.01) {
      // 手势松手：用弹簧承接速度，避免固定曲线“断一下”
      c.animateWith(SpringSimulation(
        SpringDescription.withDampingRatio(mass: 1, stiffness: 300, ratio: 0.9),
        c.value,
        target,
        velocity.clamp(-3.0, 3.0),
      ));
    } else {
      c.animateTo(
        target,
        // 展开保持 400ms 的从容感；收回用 300ms，避免“慢半拍”
        duration: target == 1 ? UiV2Motion.d4 : UiV2Motion.d3,
        curve: target == 1 ? UiV2Motion.enter : UiV2Motion.exit,
      );
    }
  }

  /// 直接设置进度（仅供测试/复位）
  void setValue(double v) {
    _controller?.value = v.clamp(0.0, 1.0);
  }

  /// 拖拽开始
  void beginDrag() {
    _controller?.stop();
    dragging = true;
    _dragStart = value;
    _dragOffset = 0;
  }

  /// 拖拽更新：dy 为手指位移（向上为负），distance 为有效行程
  void dragBy(double dy, double distance) {
    if (_controller == null || distance <= 0) return;
    _dragOffset += dy;
    // 手指向下 = 收起方向（dy > 0）。方向只影响蒙层强度，不影响进度。
    if (dy != 0) _closing = dy > 0;
    _controller!.value =
        (_dragStart + (-_dragOffset) / distance).clamp(0.0, 1.0);
  }

  /// 手势取消：复位拖拽状态，按当前位置回到最近一端
  void cancelDrag() {
    dragging = false;
    if (value > 0.5) {
      open();
    } else {
      close();
    }
  }

  /// 拖拽结束：返回是否展开
  ///
  /// 上滑快速轻扫（velocity < -600）也算展开；下滑快速（>600）收起。
  bool endDrag(double velocity, {bool fromPage = false}) {
    dragging = false;
    // 从播放页关闭：轻微下拉/向下速度就应关闭，不要等半屏；
    // 从播放条打开：仍按原来的 50% 行程判定。
    final shouldOpen = fromPage
        ? (velocity < -600 || (value > 0.85 && velocity < 200))
        : (velocity < -600 || (value > 0.5 && velocity <= 600));
    // 把手指速度换成控制器速度：上滑为负 → 控制器正向；下滑为正 → 反向
    final controllerVelocity = (-velocity / 600).clamp(-3.0, 3.0);
    if (shouldOpen) {
      open(velocity: controllerVelocity);
    } else {
      close(velocity: controllerVelocity);
    }
    return shouldOpen;
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }
}

/// 全局播放页 flow
final nowPlayingFlowProvider = Provider<NowPlayingFlow>((ref) {
  final flow = NowPlayingFlow();
  ref.onDispose(flow.dispose);
  return flow;
});

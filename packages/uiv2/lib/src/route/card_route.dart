/// iOS 27 卡片推入转场：新页位移入场，被覆盖页左移 30% 并变暗 10%
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'card_transition.dart';
import 'drag_back.dart';
import 'motion.dart';

/// 卡片推入的固定时长（由弹簧推出，约 459ms）
final Duration cardSettleDuration = settlingTimeOf(pushSpring, pushSpeed);

/// 给 PageRoute 装上卡片推入 + 拖拽返回
mixin CardRouteMixin<T> on DragBackRouteMixin<T>, CardCoveredTransitionMixin<T> {
  @override
  ValueListenable<double> get cardTransitionOverdrag => overdrag;
  @override
  Duration get transitionDuration => cardSettleDuration;

  @override
  Duration get reverseTransitionDuration => cardSettleDuration;

  /// 两个方向都用同一根弹簧；pop 时用控制器当前速度，保证中断不跳变
  @override
  Simulation? createSimulation({required bool forward}) {
    final c = controller;
    if (c == null) return null;
    final velocity = forward ? pushSpeed : c.velocity;
    return ArrivingSimulation(
      SpringSimulation(
        pushSpring,
        c.value,
        forward ? 1.0 : 0.0,
        velocity,
        tolerance: settleTolerance,
      ),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return dragBackDetector(
      ValueListenableBuilder<bool>(
        valueListenable: isDragBackActive,
        builder: (context, active, _) {
          if (active) {
            return dragBackSlide(animation, child);
          }
          // 自入 + 被覆盖位移统一由 CardCoveredTransitionMixin 提供
          return super.buildTransitions(
            context,
            animation,
            secondaryAnimation,
            child,
          );
        },
      ),
    );
  }
}

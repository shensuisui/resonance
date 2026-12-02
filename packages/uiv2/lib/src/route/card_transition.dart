/// 卡片转场位移层：新页位移入场 + 被覆盖页左移 30% 并压暗 10%
///
/// 一级页（RootPageRoute）与二级页（CardPageRoute）共用这一层：
/// * 一级页自身不推入（动画固定为已完成），只在被二级页覆盖时做左移/压暗；
/// * 二级页既做自身推入，也做被更上层页面覆盖时的左移。
///
/// 之前这段位移只写在 CardRouteMixin 里，RootPageRoute 没有 buildTransitions，
/// 所以「我的 → 设置」时被覆盖的一级页完全不动（实测 0px）。
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// 被覆盖页左移系数（30% 宽）
const double kUiV2CoveredShiftRatio = 0.3;

/// 被覆盖页压暗透明度（10% 黑）
const double kUiV2CoveredDarkenAlpha = 0.1;

/// 给任意 TransitionRoute 装上「被覆盖页位移」能力
///
/// 自身推入是否生效由 [cardTransitionSelfEnabled] 控制：一级页为 false，
/// 只跟随 secondaryAnimation 左移；二级页为 true，同时使用自身 animation。
mixin CardCoveredTransitionMixin<T> on ModalRoute<T> {
  /// 被覆盖页位移使用的拖拽超量（无拖拽返回的路由返回恒定 0）
  ValueListenable<double> get cardTransitionOverdrag;

  /// 本页自身是否参与推入位移（一级页 false）
  bool get cardTransitionSelfEnabled => true;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final radius =
        MediaQuery.maybeDisplayCornerRadiiOf(context) ?? BorderRadius.zero;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return UiV2CardTransition(
      animation: cardTransitionSelfEnabled
          ? animation
          : const AlwaysStoppedAnimation<double>(1),
      secondaryAnimation: secondaryAnimation,
      overdrag: cardTransitionOverdrag,
      radius: radius,
      devicePixelRatio: dpr,
      child: child,
    );
  }
}

/// 卡片位移 RenderObject 的 Widget 包装
class UiV2CardTransition extends SingleChildRenderObjectWidget {
  /// 本页推入动画（0=完全在右侧，1=已就位）
  final Animation<double> animation;

  /// 被更上层页面覆盖的进度（0=未被覆盖，1=完全覆盖）
  final Animation<double> secondaryAnimation;

  /// 拖拽返回超量（0..1）
  final ValueListenable<double> overdrag;

  /// 屏幕圆角
  final BorderRadius radius;

  /// 设备像素比（位移对齐物理像素）
  final double devicePixelRatio;

  /// 构造
  const UiV2CardTransition({
    required this.animation,
    required this.secondaryAnimation,
    required this.overdrag,
    required this.radius,
    required this.devicePixelRatio,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderCardTransition(
        animation: animation,
        secondaryAnimation: secondaryAnimation,
        overdrag: overdrag,
        radius: radius,
        devicePixelRatio: devicePixelRatio,
        textDirection: Directionality.of(context),
      );

  @override
  void updateRenderObject(
      BuildContext context, _RenderCardTransition renderObject) {
    renderObject
      ..animation = animation
      ..secondaryAnimation = secondaryAnimation
      ..overdrag = overdrag
      ..radius = radius
      ..devicePixelRatio = devicePixelRatio
      ..textDirection = Directionality.of(context);
  }
}

class _RenderCardTransition extends RenderProxyBox {
  _RenderCardTransition({
    required Animation<double> animation,
    required Animation<double> secondaryAnimation,
    required ValueListenable<double> overdrag,
    required BorderRadius radius,
    required double devicePixelRatio,
    required TextDirection textDirection,
  })  : _animation = animation,
        _secondaryAnimation = secondaryAnimation,
        _overdrag = overdrag,
        _radius = radius,
        _devicePixelRatio = devicePixelRatio,
        _textDirection = textDirection {
    _animation.addListener(_onTick);
    _secondaryAnimation.addListener(_onTick);
    _overdrag.addListener(_onTick);
  }

  Animation<double> _animation;
  Animation<double> _secondaryAnimation;
  ValueListenable<double> _overdrag;
  BorderRadius _radius;
  double _devicePixelRatio;
  TextDirection _textDirection;

  set animation(Animation<double> value) {
    if (identical(value, _animation)) return;
    _animation.removeListener(_onTick);
    _animation = value..addListener(_onTick);
    _onTick();
  }

  set secondaryAnimation(Animation<double> value) {
    if (identical(value, _secondaryAnimation)) return;
    _secondaryAnimation.removeListener(_onTick);
    _secondaryAnimation = value..addListener(_onTick);
    _onTick();
  }

  set overdrag(ValueListenable<double> value) {
    if (identical(value, _overdrag)) return;
    _overdrag.removeListener(_onTick);
    _overdrag = value..addListener(_onTick);
    _onTick();
  }

  set radius(BorderRadius value) {
    if (value == _radius) return;
    _radius = value;
    _onTick();
  }

  set devicePixelRatio(double value) {
    if (value == _devicePixelRatio) return;
    _devicePixelRatio = value;
    _onTick();
  }

  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    _onTick();
  }

  void _onTick() {
    if (attached) markNeedsPaint();
  }

  TransformLayer? _transformLayer;
  ClipRSuperellipseLayer? _clipLayer;

  double get _covered => _secondaryAnimation.value;

  double _dxFor(Size size) {
    var dx = (1 - _animation.value - _overdrag.value) * size.width;
    dx = (dx * _devicePixelRatio).round() / _devicePixelRatio;
    if (_textDirection == TextDirection.rtl) dx = -dx;
    return dx;
  }

  double _coveredDxFor(Size size) {
    final covered = math.min(_covered, 1.0);
    var dx = -kUiV2CoveredShiftRatio * size.width * covered;
    dx = (dx * _devicePixelRatio).round() / _devicePixelRatio;
    if (_textDirection == TextDirection.rtl) dx = -dx;
    return dx;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final size = this.size;
    final dx = _dxFor(size);
    final coveredDx = _coveredDxFor(size);
    final settled = _animation.isCompleted && _covered == 0;
    if (settled) {
      _transformLayer = null;
      _clipLayer = null;
      super.paint(context, offset);
      return;
    }

    final translate = coveredDx + dx;
    final oldTransform = _transformLayer?.attached == true ? _transformLayer : null;
    final oldClip = _clipLayer?.attached == true ? _clipLayer : null;
    _transformLayer = context.pushTransform(
      needsCompositing,
      offset,
      Matrix4.translationValues(translate, 0, 0),
      (context, offset) {
        _paintShadow(context, size, dx);
        final rect = Offset.zero & size;
        final shape = _shapeFor(rect, _radius);
        _clipLayer = context.pushClipRSuperellipse(
          needsCompositing,
          offset,
          rect,
          shape,
          (context, offset) {
            super.paint(context, offset);
            if (_covered > 0) {
              final paint = Paint()
                ..color = Color.from(
                  alpha: kUiV2CoveredDarkenAlpha * math.min(_covered, 1.0),
                  red: 0,
                  green: 0,
                  blue: 0,
                );
              context.canvas.drawRect(offset & size, paint);
            }
          },
          clipBehavior: Clip.hardEdge,
          oldLayer: oldClip,
        );
      },
      oldLayer: oldTransform,
    );
  }

  void _paintShadow(PaintingContext context, Size size, double dx) {
    if (_animation.isCompleted) return;
    if (dx == 0) return;
    // 前缘外侧线性渐变；4% 黑；sigma 12；宽 3×sigma
    const sigma = 12.0;
    const width = 3 * sigma;
    const stops = <double>[0, 1 / 6, 1 / 3, 1 / 2, 2 / 3, 1];
    const factors = <double>[0.5, 0.3085, 0.1587, 0.0668, 0.0228, 0.0];
    final colors = <Color>[
      for (final f in factors)
        Color.from(alpha: 0.04 * f, red: 0, green: 0, blue: 0),
    ];
    final left = dx > 0;
    final rect = Rect.fromLTWH(
      left ? -width : size.width,
      0,
      width,
      size.height,
    );
    final shader = LinearGradient(
      begin: left ? Alignment.centerRight : Alignment.centerLeft,
      end: left ? Alignment.centerLeft : Alignment.centerRight,
      colors: colors,
      stops: stops,
    ).createShader(rect);
    context.canvas.drawRect(rect, Paint()..shader = shader);
  }

  RSuperellipse _shapeFor(Rect rect, BorderRadius radius) {
    return RSuperellipse.fromLTRBAndCorners(
      rect.left,
      rect.top,
      rect.right,
      rect.bottom,
      topLeft: radius.topLeft,
      topRight: radius.topRight,
      bottomRight: radius.bottomRight,
      bottomLeft: radius.bottomLeft,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final dx = _dxFor(size) + _coveredDxFor(size);
    transform.translateByDouble(dx, 0.0, 0.0, 1.0);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final dx = _dxFor(size) + _coveredDxFor(size);
    final local = position - Offset(dx, 0);
    if (!(Offset.zero & size).contains(local)) return false;
    return super.hitTestChildren(result, position: local);
  }

  @override
  void detach() {
    super.detach();
    _transformLayer = null;
    _clipLayer = null;
  }

  @override
  void dispose() {
    _animation.removeListener(_onTick);
    _secondaryAnimation.removeListener(_onTick);
    _overdrag.removeListener(_onTick);
    super.dispose();
  }
}

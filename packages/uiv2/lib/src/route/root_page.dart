/// go_router 桥：首屏页不播转场（时长 0）
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'card_transition.dart';
import 'route_surface.dart';

/// 一级页（每个 tab 的首屏）
class RootPage<T> extends Page<T> {
  /// 页面内容
  final Widget child;

  /// 构造
  const RootPage({required this.child, super.key, super.name});

  @override
  Route<T> createRoute(BuildContext context) =>
      RootPageRoute<T>(settings: this, builder: (_) => child);
}

/// 零时长根路由
///
/// 自身不播推入动画（transitionDuration = 0），但作为被覆盖页仍要跟随
/// 二级页的 secondaryAnimation 左移 30% 并压暗——复用 [CardCoveredTransitionMixin]。
class RootPageRoute<T> extends PageRoute<T> with CardCoveredTransitionMixin<T> {
  /// 页面构造器
  final WidgetBuilder builder;

  /// 无拖拽返回，被覆盖位移的超量恒为 0
  final ValueNotifier<double> _zeroOverdrag = ValueNotifier<double>(0);

  /// 构造
  RootPageRoute({required this.builder, super.settings});

  @override
  ValueListenable<double> get cardTransitionOverdrag => _zeroOverdrag;

  /// 一级页只做被覆盖位移，不做自身推入
  @override
  bool get cardTransitionSelfEnabled => false;

  @override
  void dispose() {
    _zeroOverdrag.dispose();
    super.dispose();
  }

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  bool get maintainState => true;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get opaque => true;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) =>
      Semantics(
        scopesRoute: true,
        explicitChildNodes: true,
        child: RouteSurface(child: builder(context)),
      );

  // 首屏自身不参与推入，但作为被覆盖页仍要接收 secondaryAnimation（左移 30%）
  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) => true;

  @override
  set offstage(bool value) {}
}

/// 底部停靠区统一入口：按 DockStyle 选播放条 + Tab，并收口安全区/间距/播放页过渡。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../now_playing_flow.dart';
import '../player_bar.dart';
import '../shell_parts.dart';
import 'dock_style.dart';
import 'player_bar_capsule.dart';
import 'player_bar_mini.dart';
import 'tab_bar_capsule.dart';
import 'tab_bar_text.dart';

/// 按方案取播放条（供外壳与播放页克隆共用）。
Widget uiV2DockPlayer(
  UiV2DockStyle style, {
  required bool wide,
  required bool tablet,
  required bool applyBottomSafeArea,
  bool clone = false,
}) =>
    switch (style) {
      UiV2DockStyle.classic => UiV2PlayerBar(
          wide: wide,
          tablet: tablet,
          applyBottomSafeArea: applyBottomSafeArea,
          clone: clone,
        ),
      UiV2DockStyle.capsule => UiV2CapsulePlayerBar(
          wide: wide,
          tablet: tablet,
          applyBottomSafeArea: applyBottomSafeArea,
          clone: clone,
        ),
      UiV2DockStyle.mini => UiV2MiniPlayerBar(
          wide: wide,
          tablet: tablet,
          applyBottomSafeArea: applyBottomSafeArea,
          clone: clone,
        ),
    };

/// 按方案取 TabBar。
Widget uiV2DockTabBar(UiV2DockStyle style) => switch (style) {
      UiV2DockStyle.classic => const UiV2TabBar(),
      UiV2DockStyle.capsule => const UiV2CapsuleTabBar(),
      UiV2DockStyle.mini => const UiV2TextTabBar(),
    };

/// 播放页过渡用的克隆播放条（贴在 morph 卡片顶部）。
Widget uiV2DockCloneBar(UiV2DockStyle style) => uiV2DockPlayer(
      style,
      wide: false,
      tablet: false,
      applyBottomSafeArea: false,
      clone: true,
    );

/// 底部停靠区：宽屏固定经典通栏；窄屏按方案切换。
class UiV2BottomDock extends ConsumerWidget {
  /// 当前方案
  final UiV2DockStyle style;

  /// 是否宽屏（≥768）
  final bool wide;

  /// 是否平板口径
  final bool tablet;

  /// 是否显示底部 Tab（二级页隐藏）
  final bool showTab;

  /// 构造底部停靠区
  const UiV2BottomDock({
    super.key,
    required this.style,
    required this.wide,
    required this.tablet,
    required this.showTab,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    // 宽屏固定经典通栏（侧栏布局），不做切换。
    if (wide) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _FadingPlayer(
            child: uiV2DockPlayer(
              UiV2DockStyle.classic,
              wide: true,
              tablet: tablet,
              applyBottomSafeArea: true,
            ),
          ),
        ],
      );
    }

    if (style == UiV2DockStyle.classic) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _FadingPlayer(
            child: uiV2DockPlayer(
              UiV2DockStyle.classic,
              wide: false,
              tablet: false,
              applyBottomSafeArea: !showTab,
            ),
          ),
          if (showTab)
            _PushedTab(
              travel: 60 + bottomInset,
              child: const UiV2TabBar(),
            ),
        ],
      );
    }

    final player = _FadingPlayer(
      child: uiV2DockPlayer(
        style,
        wide: false,
        tablet: false,
        applyBottomSafeArea: false,
      ),
    );
    final tab = showTab
        ? _PushedTab(
            travel: uiV2DockTabHeight(style) + bottomInset,
            child: uiV2DockTabBar(style),
          )
        : null;

    return Padding(
      padding: EdgeInsets.only(left: 15, right: 15, bottom: bottomInset + 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          player,
          if (tab != null) ...[
            SizedBox(height: uiV2DockGap(style)),
            tab,
          ],
        ],
      ),
    );
  }
}

/// 播放页展开时淡出
class _FadingPlayer extends ConsumerWidget {
  final Widget child;
  const _FadingPlayer({required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = ref.watch(nowPlayingFlowProvider);
    return ListenableBuilder(
      listenable: flow,
      builder: (context, _) {
        final fade = 1 - ((flow.value - 0.10) / 0.25).clamp(0.0, 1.0);
        return Opacity(opacity: fade, child: child);
      },
    );
  }
}

/// 播放页展开时 Tab 整体下移
class _PushedTab extends ConsumerWidget {
  final Widget child;
  final double travel;
  const _PushedTab({required this.child, required this.travel});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = ref.watch(nowPlayingFlowProvider);
    return ListenableBuilder(
      listenable: flow,
      builder: (context, _) {
        return Transform.translate(
          offset: Offset(0, flow.value * travel),
          child: IgnorePointer(
            ignoring: flow.value > 0.1,
            child: child,
          ),
        );
      },
    );
  }
}

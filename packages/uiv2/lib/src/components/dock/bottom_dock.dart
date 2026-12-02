/// 底部停靠区统一入口：按 DockStyle 选播放条 + Tab，并收口安全区/间距/播放页过渡。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/tokens.dart';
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

    final t = UiV2Theme.of(context);
    final playerRaw = uiV2DockPlayer(
      style,
      wide: false,
      tablet: false,
      applyBottomSafeArea: false,
    );
    final player = _FadingPlayer(child: playerRaw);

    // 迷你方案：播放条左右留 15；纯文字 Tab 通栏到屏边、直角、不透明并贴底
    // （含底部安全区），条与 Tab 之间无间距。
    if (style == UiV2DockStyle.mini) {
      final fv = ref.watch(nowPlayingFlowProvider).value;
      final fade = 1 - ((fv - 0.10) / 0.25).clamp(0.0, 1.0);
      return Opacity(
        opacity: fade,
        child: _DockScrim(
          height: uiV2DockScrimHeight(style),
          color: t.surface,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: EdgeInsets.only(
                  left: 15,
                  right: 15,
                  bottom: showTab ? 0 : bottomInset,
                ),
                child: playerRaw,
              ),
              if (showTab)
                _PushedTab(
                  travel: uiV2DockTabHeight(style) + bottomInset,
                  child: Container(
                    color: t.surface,
                    padding: EdgeInsets.only(bottom: bottomInset),
                    child: SizedBox(
                      height: uiV2DockTabHeight(style),
                      child: uiV2DockTabBar(style),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    // 胶囊方案：底部留白一级页 安全区+6、二级页 安全区+0。
    return Padding(
      padding: EdgeInsets.only(
        left: 15,
        right: 15,
        bottom: bottomInset + (showTab ? 6 : 0),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          player,
          if (showTab) ...[
            SizedBox(height: uiV2DockGap(style)),
            _PushedTab(
              travel: uiV2DockTabHeight(style) + bottomInset,
              child: uiV2DockTabBar(style),
            ),
          ],
        ],
      ),
    );
  }
}

/// 底部蒙层：底部为 Tab 底色（不透明），向上渐隐到透明，避免列表内容从条四周透出。
class _DockScrim extends StatelessWidget {
  final double height;
  final Color color;
  final Widget child;

  const _DockScrim({
    required this.height,
    required this.color,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: CustomPaint(
            painter: _DockScrimPainter(color: color, fadeHeight: height),
          ),
        ),
        child,
      ],
    );
  }
}

class _DockScrimPainter extends CustomPainter {
  final Color color;
  final double fadeHeight;

  _DockScrimPainter({required this.color, required this.fadeHeight});

  @override
  void paint(Canvas canvas, Size size) {
    if (fadeHeight <= 0 || size.height <= 0) {
      canvas.drawRect(Offset.zero & size, Paint()..color = color);
      return;
    }
    final stop = (fadeHeight / size.height).clamp(0.0, 1.0);
    final shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [color.withValues(alpha: 0), color, color],
      stops: [0, stop, 1],
    ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_DockScrimPainter old) =>
      old.color != color || old.fadeHeight != fadeHeight;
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

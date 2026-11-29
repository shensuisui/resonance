/// 设置页用的「底部停靠区」真实组件预览（缩小、不可点）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/tokens.dart';
import '../player_bar.dart';
import '../shell_parts.dart';
import 'dock_style.dart';
import 'player_bar_capsule.dart';
import 'player_bar_mini.dart';
import 'tab_bar_capsule.dart';
import 'tab_bar_text.dart';

/// 真实组件预览：按方案渲染「播放条 + Tab」，缩放且忽略点击，仅用于设置页目检。
class UiV2DockPreview extends ConsumerWidget {
  /// 方案
  final UiV2DockStyle style;

  /// 构造预览
  const UiV2DockPreview({super.key, required this.style});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = UiV2Theme.of(context);
    return Container(
      height: 176,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: t.bg,
        borderRadius: UiV2Radii.brLg,
        border: Border.all(color: t.line),
      ),
      // 用 FittedBox 等比缩到容器内：三种方案的自然高度不同（经典通栏最高），
      // 固定 scale 会让最高的经典方案超出 176 高度、在调试模式下画出黄黑溢出条。
      // 交给 FittedBox 按 maxWidth/height 取更小的缩放比，既保留真实组件又能保证
      // 任何方案都不越界。
      child: IgnorePointer(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.bottomCenter,
            child: SizedBox(width: 400, child: _PreviewDock(style: style)),
          ),
        ),
      ),
    );
  }
}

/// 预览内部：按方案组合真实播放条 + Tab。
class _PreviewDock extends StatelessWidget {
  final UiV2DockStyle style;
  const _PreviewDock({required this.style});

  @override
  Widget build(BuildContext context) {
    switch (style) {
      case UiV2DockStyle.classic:
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: const [
            UiV2PlayerBar(
              wide: false,
              tablet: false,
              applyBottomSafeArea: false,
              // 预览不是真实播放条：置 clone 避免与外壳播放条共用同一个
              // GlobalKey（否则同树渲染会报 “Multiple widgets used the same GlobalKey”）。
              clone: true,
            ),
            UiV2TabBar(),
          ],
        );
      case UiV2DockStyle.capsule:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              UiV2CapsulePlayerBar(
                wide: false,
                tablet: false,
                applyBottomSafeArea: false,
                // 预览不是真实播放条：置 clone，避免与外壳播放条共用 GlobalKey
                clone: true,
              ),
              SizedBox(height: 10),
              UiV2CapsuleTabBar(),
            ],
          ),
        );
      case UiV2DockStyle.mini:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              UiV2MiniPlayerBar(
                wide: false,
                tablet: false,
                applyBottomSafeArea: false,
                // 预览不是真实播放条：置 clone，避免与外壳播放条共用 GlobalKey
                clone: true,
              ),
              SizedBox(height: 20),
              UiV2TextTabBar(),
            ],
          ),
        );
    }
  }
}

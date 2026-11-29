/// 胶囊悬浮 Tab 卡（参考图一，仅窄屏）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/icons.dart';
import '../../design/motion.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../router.dart';

/// 悬浮圆角 Tab 卡：高 82、圆角 上 8 / 下 24；图标 16 + 文字 12；选中椭圆 51x29（只包图标）。
class UiV2CapsuleTabBar extends ConsumerWidget {
  /// 构造胶囊 Tab 卡
  const UiV2CapsuleTabBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = UiV2Theme.of(context);
    final nav = ref.watch(navProvider);
    final active = activeBranch(nav, wide: false);
    return Container(
      height: 82,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: t.surface,
        border: Border.all(color: t.line),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(8),
          topRight: Radius.circular(8),
          bottomLeft: Radius.circular(24),
          bottomRight: Radius.circular(24),
        ),
        boxShadow: t.shadow2,
      ),
      child: Row(
        children: [
          for (final dest in kTabDestinations)
            Expanded(
              child: _CapsuleTab(
                key: ValueKey('tab_' + dest.route),
                destination: dest,
                selected: active == dest.route,
                onTap: () => ref.read(navProvider.notifier).go(dest.route),
              ),
            ),
        ],
      ),
    );
  }
}

/// 单个胶囊 Tab
class _CapsuleTab extends StatelessWidget {
  final NavDestination destination;
  final bool selected;
  final VoidCallback onTap;

  const _CapsuleTab({
    super.key,
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final t = UiV2Theme.of(context);
    final fg = selected ? t.accent : t.textDim;
    return Semantics(
      label: destination.label,
      selected: selected,
      button: true,
      child: UiV2Pressable(
        onTap: onTap,
        radius: UiV2Radii.brMd,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 51,
              height: 29,
              decoration: selected
                  ? BoxDecoration(
                      color: t.accentSoft,
                      borderRadius: UiV2Radii.brPill,
                    )
                  : null,
              alignment: Alignment.center,
              child: UiV2Icon(destination.icon, size: 16, color: fg),
            ),
            const SizedBox(height: 4),
            Text(
              destination.label,
              style: UiV2Text.tabLabel.copyWith(
                fontSize: 12,
                color: selected ? t.accent : t.textMute,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 纯文字 Tab（参考图二，仅窄屏）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/motion.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../router.dart';
import 'dock_style.dart';

/// 纯文字 Tab：4 项，字号 15；选中白色加粗，未选中 textMute；无卡片无图标。
class UiV2TextTabBar extends ConsumerWidget {
  /// 构造纯文字 Tab
  const UiV2TextTabBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = UiV2Theme.of(context);
    final nav = ref.watch(navProvider);
    final active = activeBranch(nav, wide: false);
    return SizedBox(
      height: uiV2DockTabHeight(UiV2DockStyle.mini),
      child: Padding(
        // 上下留白把文字摆在 54 高 Tab 区的中偏下：顶部 18、底部 13。
        padding: const EdgeInsets.only(top: 18, bottom: 13),
        child: Row(
          children: [
            for (final dest in kTabDestinations)
              Expanded(
                child: Semantics(
                  label: dest.label,
                  selected: active == dest.route,
                  button: true,
                  child: UiV2Pressable(
                    key: ValueKey('tab_' + dest.route),
                    onTap: () => ref.read(navProvider.notifier).go(dest.route),
                    radius: UiV2Radii.brSm,
                    child: Center(
                      child: Text(
                        dest.label,
                        style: UiV2Text.tabLabel.copyWith(
                          fontSize: 15,
                          color: active == dest.route ? t.text : t.textMute,
                          fontWeight: active == dest.route
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

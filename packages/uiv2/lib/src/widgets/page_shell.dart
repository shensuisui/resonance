/// 页面骨架 —— 对应原型的 .page / .page--detail / .page__head / .page__sub
/// 与断点决定的 --gutter（16 / 24 / 32 / 40）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../components/dock/dock_style.dart';
import '../design/tokens.dart';
import '../design/typography.dart';
import '../providers/providers.dart';
import '../router.dart';

/// 页面左右留白（--gutter）
double uiV2GutterFor(double width) {
  if (width >= UiV2Breakpoints.large) return 40;
  if (width >= UiV2Breakpoints.desktop) return 32;
  if (width >= UiV2Breakpoints.wide) return 24;
  return 16;
}

/// 页面骨架：滚动容器 + 最大宽度 + 留白
class PageShell extends ConsumerWidget {
  /// 页面内容
  final Widget child;

  /// 是否为滚动容器（详情页在窄屏把搜索框之类钉在顶部的场景不需要外层滚动）
  final bool scrollable;

  /// 顶部额外留白倍数（详情页 padding-top 16）
  final double topPadding;

  /// 构造页面骨架
  const PageShell({
    super.key,
    required this.child,
    this.scrollable = true,
    this.topPadding = UiV2Spacing.s5,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final gutter = uiV2GutterFor(width);
    // 平板档（768–1023）内容区上移让出浮动返回键（原型 .view{padding-top:72px}）
    final floatBackSpace =
        width >= UiV2Breakpoints.wide && width < UiV2Breakpoints.desktop;

    // 悬浮底栏（窄屏胶囊/迷你）会盖住内容底部，这里预留等高的滚动余量。
    final dockStyle = ref.watch(dockStyleProvider);
    final nav = ref.watch(navProvider);
    final showTab = kRootMobile.contains(nav.current.name);
    final double dockReserve =
        (width < UiV2Breakpoints.wide)
            ? uiV2DockPlayerHeight(dockStyle) +
                uiV2DockGap(dockStyle) +
                (showTab ? uiV2DockTabHeight(dockStyle) : 0) +
                22
            : 0;

    final content = Padding(
      padding: EdgeInsets.fromLTRB(
        gutter,
        topPadding + (floatBackSpace ? 56 : 0),
        gutter,
        UiV2Spacing.s8 + dockReserve,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: width >= UiV2Breakpoints.large
              ? UiV2Metrics.contentMaxLarge
              : UiV2Metrics.contentMax,
        ),
        child: child,
      ),
    );

    return scrollable
        ? SingleChildScrollView(
            primary: false,
            child: Align(alignment: Alignment.topCenter, child: content),
          )
        : Align(alignment: Alignment.topCenter, child: content);
  }
}

/// 页面头部（.page__head）
class PageHead extends StatelessWidget {
  /// 主标题
  final String title;

  /// 副标题
  final String? sub;

  /// 右侧动作（按钮 / 更多）
  final Widget? action;

  /// 紧凑标题（.page__head--compact，22px）
  final bool compact;

  /// 手机端是否保留大标题（默认顶栏已显示标题，PageHead 只留副标题）
  final bool keepTitleOnMobile;

  /// 构造页面头部
  const PageHead({
    super.key,
    required this.title,
    this.sub,
    this.action,
    this.compact = false,
    this.keepTitleOnMobile = false,
  });

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final narrow = width < UiV2Breakpoints.wide;
    final t = UiV2Theme.of(context);

    final subBlock = sub != null && sub!.isNotEmpty
        ? ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Text(
              sub!,
              style: UiV2Text.bodyDim.copyWith(color: t.textDim),
            ),
          )
        : null;

    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: (compact ? UiV2Text.sectionTitle : UiV2Text.pageTitle)
              .copyWith(color: t.text),
        ),
        if (subBlock != null) ...[
          const SizedBox(height: UiV2Spacing.s2),
          subBlock,
        ],
      ],
    );

    if (narrow) {
      // 手机端标题已由页面顶栏承担：PageHead 只保留副标题/操作，避免双标题；
      // 但欢迎语这类“内容性标题”用 keepTitleOnMobile 保留。
      if (!keepTitleOnMobile) {
        if (subBlock == null && action == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: UiV2Spacing.s4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (subBlock != null) subBlock,
              if (action != null) ...[
                const SizedBox(height: UiV2Spacing.s4),
                action!,
              ],
            ],
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: UiV2Spacing.s5),
        child: titleBlock,
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: UiV2Spacing.s5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(child: titleBlock),
          if (action != null) ...[
            const SizedBox(width: UiV2Spacing.s4),
            action!,
          ],
        ],
      ),
    );
  }
}

/// 纯文本块（用于简易说明段）
class PageBody extends StatelessWidget {
  /// 子组件
  final Widget child;

  /// 构造内容块
  const PageBody({super.key, required this.child});

  @override
  Widget build(BuildContext context) => PageShell(child: child);
}

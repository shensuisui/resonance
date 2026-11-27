/// 移动端页面级顶栏（顶栏下沉到页面，随路由一起做转场）
library;

import 'package:core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/providers.dart';
import '../router.dart';
import 'shell_parts.dart';

/// 页面级顶栏
///
/// **路由身份必须由页面自己带着**，不能读全局 `navProvider.current`：
/// push 转场时新旧两页同时挂载，如果都看全局当前页，离场页会被目标页的
/// showBack/title 污染（表现为“我的页面 push 过程中冒出返回键”）。
class UiV2MobilePageChrome extends ConsumerWidget {
  /// 本页路由名（冻结）
  final String routeName;

  /// 本页路由参数（冻结）
  final String routeParam;

  /// 页面内容
  final Widget child;

  /// 构造
  const UiV2MobilePageChrome({
    super.key,
    required this.routeName,
    this.routeParam = '',
    required this.child,
  });

  /// 本页标题（歌单详情取真实歌单名）
  String _title(WidgetRef ref) {
    if (routeName == 'playlist') {
      final list = ref.watch(playlistsProvider).value ?? const <Playlist>[];
      for (final p in list) {
        if (p.id == routeParam) return p.name;
      }
    }
    return titleOf(NavEntry(routeName, routeParam));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showBack = !kRootMobile.contains(routeName);
    return Column(
      children: [
        UiV2TopBar(
          title: _title(ref),
          showBack: showBack,
          showTitle: true,
        ),
        Expanded(child: child),
      ],
    );
  }
}

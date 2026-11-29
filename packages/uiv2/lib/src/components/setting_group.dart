/// 设置组与组尾插槽 —— 把「行列表 + 分隔线 + 自定义尾块」收成一个组件。
///
/// 之前每个设置组都要手拼 `UiV2Panel(padding: zero) + Column + Padding(16,0,16,16)`，
/// 且分隔线由每一行自己用 `divider: false` 收尾（漏一行就断线）。这里把
/// 分隔线的所有权收回到组：行统一不画线，由组按 [UiV2DividerMode] 统一下发。
library;

import 'package:flutter/material.dart';

import '../design/tokens.dart';
import '../design/typography.dart';

/// 分隔线档位。
enum UiV2DividerMode {
  /// 相邻行之间画，最后一行之后不画（绝大多数组）。
  auto,

  /// 每行之后都画，含最后一行（下方紧跟非同组内容、需要视觉分隔时）。
  always,

  /// 整组不画（纯内容组，如「本地音乐」这种一组只有一个值行 + 说明段）。
  none,
}

/// 设置组：行列表 + 分隔线 + 组尾自由插槽。
///
/// * [rows] 里每个行组件不要再传 `divider: true/false`，线由组画；
/// * [footer] 放只属于本组的尾块（状态块 / 按钮组 / 进度条 / 预览块）；
/// * [footerDivider] 默认 `false`：行本身有下内边距，再画线会显得拥挤；
/// * [footerPadding] 默认左右 16、上 0、下 16（上边距由行内边距承担）。
class UiV2SettingGroup extends StatelessWidget {
  /// 行区（值行 / 说明段 / 自定义行）
  final List<Widget> rows;

  /// 组尾插槽（任意控件，可为空）
  final Widget? footer;

  /// 行间分隔线档位
  final UiV2DividerMode divider;

  /// 尾块上方是否画分隔线
  final bool footerDivider;

  /// 尾块内边距
  final EdgeInsetsGeometry footerPadding;

  /// 构造设置组
  const UiV2SettingGroup({
    super.key,
    this.rows = const <Widget>[],
    this.footer,
    this.divider = UiV2DividerMode.auto,
    this.footerDivider = false,
    this.footerPadding = const EdgeInsets.fromLTRB(
      UiV2Spacing.s4,
      0,
      UiV2Spacing.s4,
      UiV2Spacing.s4,
    ),
  });

  @override
  Widget build(BuildContext context) {
    final t = UiV2Theme.of(context);
    final children = <Widget>[];
    var trailingLine = false;

    for (var i = 0; i < rows.length; i++) {
      // 说明段紧贴上一行（是上一行的补充说明），两者之间不画线。
      if (i > 0 && _lineBetween(rows[i - 1], rows[i])) {
        children.add(_dividerLine(t));
      }
      children.add(rows[i]);
    }
    if (rows.isNotEmpty && divider == UiV2DividerMode.always) {
      children.add(_dividerLine(t));
      trailingLine = true;
    }
    if (footer != null) {
      if (footerDivider && !trailingLine) children.add(_dividerLine(t));
      children.add(Padding(padding: footerPadding, child: footer!));
    }

    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        border: Border.all(color: t.line),
        borderRadius: UiV2Radii.brLg,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  /// 相邻两项之间是否画线
  bool _lineBetween(Widget previous, Widget next) {
    if (divider == UiV2DividerMode.none) return false;
    if (previous is UiV2Note || next is UiV2Note) return false;
    return true;
  }

  /// 与行内边框同宽、同色的一条 1px 线（整宽，和 UiV2ListRow 的 divider 视觉一致）
  Widget _dividerLine(UiV2Tokens t) => Container(height: 1, color: t.line);
}

/// 组内说明段：与上一行左对齐的纯说明文字（不可点、不画分隔线）。
///
/// 用于替代「裸 `Text` + 手工 `SizedBox`」：上边距为 0（上一行自带下内边距），
/// 下边距 12，正好接组尾插槽。
class UiV2Note extends StatelessWidget {
  /// 说明文字
  final String text;

  /// 文字颜色（默认 textDim）
  final Color? color;

  /// 构造说明段
  const UiV2Note(this.text, {super.key, this.color});

  @override
  Widget build(BuildContext context) {
    final t = UiV2Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        UiV2Spacing.s4,
        0,
        UiV2Spacing.s4,
        UiV2Spacing.s3,
      ),
      child: Text(
        text,
        style: UiV2Text.hint.copyWith(color: color ?? t.textDim),
      ),
    );
  }
}

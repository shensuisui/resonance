/// 播放页歌词区的专用配色与几何参数。
///
/// 这些值来自参考图实测（取对应行区域最亮 1% 像素均值反解），**不是**从主题令牌
/// 推导出来的：歌词区压在封面派生出的暖色背景上，令牌里的纯白/纯灰会失去层次。
/// 浅色主题下对比不足时再回退令牌，见 docs/features/playpage-lyrics.md §2.5。
library;

import 'package:flutter/material.dart';

/// 歌词区三态配色（按亮度分档）
///
/// 暗色用参考图实测的暖色三件套；亮色刻意换成同色相的深色 —— 播放页在亮色主题、
/// 又没有封面时底色就是浅灰，奶白色文字会直接看不见（本机实测过）。
@immutable
class UiV2LyricStyle {
  /// 构造
  const UiV2LyricStyle({
    required this.active,
    required this.selected,
    required this.idle,
    required this.cursorLine,
    required this.blockFill,
    required this.control,
  });

  /// 当前播放行 / 拖动中选中行
  final Color active;

  /// 松手后的选中行（比拖动中暗一档）
  final Color selected;

  /// 普通行
  final Color idle;

  /// 游标线
  final Color cursorLine;

  /// 圆角块填充
  final Color blockFill;

  /// 播放三角与行尾时间
  final Color control;

  /// 暗色：参考图实测值（#FFF2D9 / #DACBB3 / #A59275）
  static const UiV2LyricStyle dark = UiV2LyricStyle(
    active: Color(0xFFFFF2D9),
    selected: Color(0xFFDACBB3),
    idle: Color(0xFFA59275),
    cursorLine: Color(0xBDFFF2D9),
    blockFill: Color(0x1FFFF2D9),
    control: Color(0xD9FFF2D9),
  );

  /// 亮色：同色相的深色，保证浅底上可读
  static const UiV2LyricStyle light = UiV2LyricStyle(
    active: Color(0xFF2E2418),
    selected: Color(0xFF6B5942),
    idle: Color(0xFF8C7B64),
    cursorLine: Color(0x8C2E2418),
    blockFill: Color(0x1A2E2418),
    control: Color(0xCC2E2418),
  );

  /// 按当前主题亮度取一套
  static UiV2LyricStyle of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

/// 歌词区几何参数
abstract final class UiV2LyricPalette {
  // ---------- 几何（逻辑像素） ----------

  /// 圆角块左右内缩
  static const double blockInset = 11;

  /// 圆角块圆角
  static const double blockRadius = 8;

  /// 圆角块相对文本行框的上下留白（块高 ≈ 行框 + 2×此值）
  static const double blockVerticalPadding = 8;

  /// 游标线在整行块高度上的相对位置（0=块顶，1=块底）
  ///
  /// 参考图实测约 0.70：文字在线上方，线落在文字与下一条之间的空档中间。
  /// 三角与时间也按这条线居中（用户要求同一中心线）。
  static const double cursorLineFraction = 0.75;

  /// 游标线左端（比圆角块再缩进一点，不顶到块边）
  static const double cursorLeftInset = 23;

  /// 游标线右端与三角/时间组之间的间隙
  static const double cursorControlGap = 16;

  /// 三角 + 行尾时间组的总宽度（用于给游标线让位，也用来给文字留安全带）
  static const double controlWidth = 30;

  /// 三角/时间距屏幕右缘（= 块内缩 + 块内再缩 16）
  static const double controlRightInset = blockInset + 16;

  /// 文字右缘与控件组左缘之间的最小间距（复现预览的留白）
  static const double textControlGap = 56;

  /// 普通行字号（当前播放行 = 此值 + [activeFontDelta]）
  static const double inactiveFontSize = 15;

  /// 当前播放行相对普通行放大的字号差
  ///
  /// 参考图里当前播放行只比普通行高一点点（字高 38px vs 29px），
  /// 放大 3pt 就能复现；再大长句就会折行。
  static const double activeFontDelta = 2;

  /// 当前播放行字号（自适应缩放的基准）
  static const double activeFontSize = inactiveFontSize + activeFontDelta;

  /// 自动缩字号的下限（按当前播放行算，普通行再减 [activeFontDelta]）
  static const double minActiveFontSize = 17;
}

/// 歌词字号自适应：让最长的一行尽量不折行。
///
/// 参考图里每句歌词都是单行；库本身不做「压字」，超宽就折行。这里在测量阶段
/// 按最长行把整列字号等比压小（有下限），是「尽量不折行」而不是「绝不折行」：
/// 压到下限仍然放不下的长句允许折行，总比把字压到看不清好。
library;

import 'package:flutter/widgets.dart';

import 'lyric_palette.dart';

/// 按最长行求歌词字号
///
/// [lines] 是当前文档的全部行文本；[baseStyle] 的 fontSize 作为基准字号；
/// [maxWidth] 是歌词文本可用的横向宽度（已扣掉内边距）。
double fitLyricFontSize({
  required List<String> lines,
  required double maxWidth,
  required TextStyle baseStyle,
  double minFontSize = UiV2LyricPalette.minActiveFontSize,
}) {
  final baseSize = baseStyle.fontSize ?? UiV2LyricPalette.inactiveFontSize;
  if (lines.isEmpty || maxWidth <= 0) return baseSize;

  final widest = widestLyricTextWidth(lines, baseStyle);
  if (widest <= maxWidth) return baseSize;

  final scaled = baseSize * (maxWidth / widest);
  if (scaled <= minFontSize) return minFontSize;

  // 字号变化后字宽不是严格线性的（字距/字体 hinting），再量一次修正。
  final refined = widestLyricTextWidth(
    lines,
    baseStyle.copyWith(fontSize: scaled),
  );
  if (refined <= maxWidth) return scaled;
  final corrected = scaled * (maxWidth / refined);
  return corrected < minFontSize ? minFontSize : corrected;
}

/// 量出最宽一行在该样式下的宽度
double widestLyricTextWidth(List<String> lines, TextStyle style) {
  var widest = 0.0;
  final painter = TextPainter(textDirection: TextDirection.ltr, maxLines: 1);
  for (final line in lines) {
    painter.text = TextSpan(text: line, style: style);
    painter.layout();
    if (painter.width > widest) widest = painter.width;
  }
  painter.dispose();
  return widest;
}

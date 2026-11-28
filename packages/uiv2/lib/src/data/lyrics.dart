/// 歌词装配 —— 只消费音乐源返回的真实 [Lyrics]。
///
/// 演示歌词已经迁到 demo_source，由规则源通过 /lyrics/{id} 返回 LRC；
/// App 内不再保存任何歌词正文，也不再有“演示文本兜底”分支。
library;

import 'package:core/core.dart';
import 'package:flutter_lyric/flutter_lyric.dart' as lyric;

/// 把音乐源歌词映射成 `flutter_lyric` 的文档。
///
/// 空行（段落间隔）跳过：库会把每一行都算进行高，保留空行会让行距忽然翻倍，
/// 且空行没有可点击的跳转时间。纯空白行同理。
lyric.LyricDocument buildLyricDocument(Lyrics? fromSource) {
  final lines = fromSource?.lines ?? const <LyricLine>[];
  return lyric.LyricDocument(
    lines: [
      for (final line in lines)
        if (line.text.trim().isNotEmpty)
          lyric.LyricLine(start: line.time, text: line.text),
    ],
  );
}

/// 把时长格式化成歌词行尾的 `mm:ss`。
///
/// 负数按 0 处理：歌词时间轴理论上不为负，但来源数据脏的时候不能让 UI 显示
/// “-1:-1”这种字样。
String formatLyricClock(Duration value) {
  final safe = value.isNegative ? Duration.zero : value;
  final minutes = safe.inMinutes.toString().padLeft(2, '0');
  final seconds = (safe.inSeconds % 60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

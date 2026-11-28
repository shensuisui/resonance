/// 歌词装配单元测试（lib/src/data/lyrics.dart）。
///
/// App 已不内置演示歌词；这里验证唯一真实来源路径、空行处理与行尾时间格式。
library;

import 'package:core/core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uiv2/src/data/lyrics.dart';

void main() {
  // 滚动歌词（flutter_lyric）的输入映射：库会把每一行都算进行高，
  // 所以段落空行必须在这里丢掉，否则界面会出现双倍行距 + 空行可点击。
  group('buildLyricDocument', () {
    test('空行与纯空白行被跳过，其余行保留原时间轴', () {
      final lyrics = Lyrics(
        songId: 'a#1',
        sourceId: 'demo',
        lines: const [
          LyricLine(time: Duration(seconds: 1), text: '第一行'),
          LyricLine(time: Duration(seconds: 2), text: ''),
          LyricLine(time: Duration(seconds: 3), text: '   '),
          LyricLine(time: Duration(seconds: 4), text: '第二行'),
        ],
      );

      final document = buildLyricDocument(lyrics);

      expect(document.lines.map((line) => line.text), ['第一行', '第二行']);
      expect(document.lines.last.start, const Duration(seconds: 4));
    });

    test('无歌词 -> 空文档，不抛异常', () {
      expect(buildLyricDocument(null).lines, isEmpty);
      expect(
        buildLyricDocument(
          Lyrics(songId: 'a#1', sourceId: 'demo', lines: const []),
        ).lines,
        isEmpty,
      );
    });

    test('乱序输入按时间排好（库内部有序，应用层不用再排）', () {
      final lyrics = Lyrics(
        songId: 'a#1',
        sourceId: 'demo',
        lines: const [
          LyricLine(time: Duration(seconds: 9), text: '后'),
          LyricLine(time: Duration(seconds: 2), text: '前'),
        ],
      );

      expect(
        buildLyricDocument(lyrics).lines.map((line) => line.text),
        ['前', '后'],
      );
    });
  });

  // 行尾时间（预览里选中的 01:11）：必须是 mm:ss 且两位补零，
  // 脏数据（负值）不能冒出负号。
  group('formatLyricClock', () {
    test('常规值两位补零', () {
      expect(formatLyricClock(Duration.zero), '00:00');
      expect(formatLyricClock(const Duration(seconds: 71)), '01:11');
      expect(
        formatLyricClock(const Duration(minutes: 59, seconds: 59)),
        '59:59',
      );
    });

    test('超过一小时仍按分钟累计（歌词行不会出现小时位）', () {
      expect(formatLyricClock(const Duration(minutes: 61, seconds: 5)), '61:05');
    });

    test('负值归零', () {
      expect(formatLyricClock(const Duration(seconds: -5)), '00:00');
    });
  });
}

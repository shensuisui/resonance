/// 播放页歌词区（三态：正常播放 / 拖动中 / 松手后）。
///
/// 设计见 docs/features/playpage-lyrics.md：
/// - 正常播放：无游标线、无块，当前行高亮；
/// - 拖动中：只有游标线，垂直对齐播放三角/时间中心；
/// - 松手后：游标线消失，整行圆角块，文字回到块中心。
///
/// 这里只做歌词区本身，不含页面骨架：谁给它多大尺寸，它就铺满多大尺寸。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_lyric/flutter_lyric.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uiv2/src/data/lyrics.dart';
import 'package:uiv2/src/design/icons.dart';
import 'package:uiv2/src/design/lyric_fit.dart';
import 'package:uiv2/src/design/lyric_palette.dart';
import 'package:uiv2/src/design/tokens.dart';
import 'package:uiv2/src/design/typography.dart';
import 'package:uiv2/src/providers/providers.dart';

/// 歌词字体回退链：主题字体（Manrope）没有中文字形，交给系统字体
const List<String> kLyricFontFallback = [
  'Microsoft YaHei',
  'PingFang SC',
  'Noto Sans SC',
  'CJK',
];

/// 播放页歌词区
class NowPlayingLyricsView extends ConsumerStatefulWidget {
  /// 构造歌词区
  const NowPlayingLyricsView({super.key, this.horizontalPadding = 24});

  /// 歌词列左右内边距（大屏可以给得更大）
  final double horizontalPadding;

  @override
  ConsumerState<NowPlayingLyricsView> createState() =>
      _NowPlayingLyricsViewState();
}

class _NowPlayingLyricsViewState extends ConsumerState<NowPlayingLyricsView> {
  /// 播放进度适配器：把 provider 的进度/播放态喂给 LyricController
  final _LyricProgressAdapter _progress = _LyricProgressAdapter();
  late final LyricController _controller = LyricController(
    progressSource: _progress,
  );

  /// 当前已装载的歌词（按对象身份判断是否换歌）
  Lyrics? _loaded;

  /// 是否正在拖动歌词（决定选中行文字色）
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _load(ref.read(lyricsProvider));
    ref.listenManual<Lyrics?>(lyricsProvider, (_, next) => _load(next));
    // 首次进度必须等视图挂上之后再灌：视图是在 build 时才 attach 的，
    // initState 里同步位置只会发布给零个监听者，歌词就不会滚到当前行。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _progress
        ..updatePosition(ref.read(positionProvider))
        ..updateAdvancing(ref.read(isPlayingProvider));
      _alignToActive();
    });
    ref.listenManual<Duration>(positionProvider, (_, next) {
      _progress.updatePosition(next);
    });
    ref.listenManual<bool>(isPlayingProvider, (_, next) {
      _progress.updateAdvancing(next);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _progress.dispose();
    super.dispose();
  }

  /// 换歌词文档；没有歌词时清空（清空保留播放位置）
  void _load(Lyrics? lyrics) {
    if (identical(lyrics, _loaded)) return;
    _loaded = lyrics;
    final document = buildLyricDocument(lyrics);
    if (document.lines.isEmpty) {
      _controller.clear();
      return;
    }
    _controller.loadDocument(document);
    // 换歌时视图会重新挂载，活动行没变就不会自动对齐，这里补一次
    _alignToActive();
  }

  /// 把视图拉回「跟随播放」并跳到活动行。
  ///
  /// 换歌/首次进页时视图是刚挂上的，库不会主动对齐；而用 [LyricController.scrollToLine]
  /// 只会滚动、不会把 following 置回 true（会留下一个"已选中"的圆角块）。
  /// [LyricController.resumeFollow] 两件事一起做。
  void _alignToActive() {
    if (_controller.activeLineIndex == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _controller.activeLineIndex == null) return;
      _controller.resumeFollow(animate: false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = ref.watch(lyricsProvider);
    if (lyrics == null || lyrics.lines.isEmpty) {
      return _emptyState(context);
    }
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return LyricView(
            controller: _controller,
            preset: _preset(lyrics, constraints.maxWidth),
            onLineTap: (details) {
              ref.read(playbackControllerProvider).seekTo(details.seekPosition);
            },
          );
        },
      ),
    );
  }

  /// 拖动开始/结束时切换选中行文字色（库只暴露一个 selectedTextColor）
  bool _onScroll(ScrollNotification notification) {
    final dragging = switch (notification) {
      // 只有手势拖动才算「拖动中」；跟随播放/吸附的动画滚动不算
      ScrollStartNotification(:final dragDetails) => dragDetails != null,
      ScrollUpdateNotification(:final dragDetails) => dragDetails != null,
      ScrollEndNotification() => false,
      _ => _dragging,
    };
    if (dragging != _dragging) {
      // 滚动通知可能发生在布局阶段，推到帧末再 setState
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || dragging == _dragging) return;
        setState(() => _dragging = dragging);
      });
    }
    return false;
  }

  /// 组装歌词预设
  LyricPreset _preset(Lyrics lyrics, double maxWidth) {
    final colors = UiV2LyricStyle.of(context);
    final style = TextStyle(
      fontFamily: kFontBody,
      // 中文在主题字体里没有字形：显式给回退链，桌面/移动/测试环境才一致
      fontFamilyFallback: kLyricFontFallback,
      fontSize: UiV2LyricPalette.inactiveFontSize,
      height: 1.5,
      color: colors.idle,
      // 显式关掉装饰：环境里的 DefaultTextStyle 可能带下划线，库会把它 merge 进来
      decoration: TextDecoration.none,
    );
    // 文字必须给右侧的三角/时间让位：居中的文字可以用到的半宽 =
    // 半屏宽 - 控件区（否则长句会压到 01:11 上面）
    final controlZone =
        UiV2LyricPalette.controlRightInset +
        UiV2LyricPalette.controlWidth +
        UiV2LyricPalette.cursorControlGap;
    final available = math.min(
      maxWidth - widget.horizontalPadding * 2,
      (maxWidth / 2 - controlZone) * 2,
    );
    // 按「当前播放行」的字号来量最长行：放大的那一行也不能折行，
    // 缩完再减回普通行字号（见 docs/features/playpage-lyrics.md §4.5）。
    final activeSize = fitLyricFontSize(
      lines: [for (final line in lyrics.lines) line.text],
      maxWidth: available,
      baseStyle: style.copyWith(fontSize: UiV2LyricPalette.activeFontSize),
      minFontSize: UiV2LyricPalette.minActiveFontSize,
    );
    final size = activeSize - UiV2LyricPalette.activeFontDelta;
    return LyricPreset(
      textStyle: style.copyWith(fontSize: size),
      activeTextStyle: style.copyWith(
        fontSize: activeSize,
        fontWeight: FontWeight.w600,
        color: colors.active,
      ),
      selectedTextColor: _dragging ? colors.active : colors.selected,
      textAlign: TextAlign.center,
      contentAlignment: LyricContentAlignment.center,
      padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
      lineSpacing: 24,
      activeAnchor: const LyricAnchor.fraction(
        0.35,
        target: LyricAnchorTarget.mainText,
      ),
      selectionAnchor: const LyricAnchor.fraction(
        0.35,
        target: LyricAnchorTarget.mainText,
      ),
      edgeFade: const LyricEdgeFade.fraction(top: 0.10, bottom: 0.14),
      highlight: const LyricHighlight.none(),
      countdown: const LyricCountdown.none(),
      selectionSnapMode: LyricSelectionSnapMode.afterScroll,
      selectionSnapDelay: const Duration(milliseconds: 260),
      // 松手不自动回播放行：块会一直留着，只有点击某行才 seek 并恢复跟随
      resumeDelay: null,
      resumeOnTap: true,
      selectionBackgroundBuilder: (context, details) =>
          _selectionDecoration(context, details, colors),
      selectionForegroundBuilder: (context, details) =>
          _selectionControls(context, details, colors),
    );
  }

  /// 背景层：拖动中画游标线，松手后画圆角块
  Widget _selectionDecoration(
    BuildContext context,
    LyricSelectionDetails details,
    UiV2LyricStyle colors,
  ) {
    final rect = details.lineRect;
    if (details.isDragging) {
      final y = _selectionLineY(rect);
      return Stack(
        children: [
          Positioned(
            key: const ValueKey('lyrics-cursor-line'),
            left: UiV2LyricPalette.cursorLeftInset,
            right:
                UiV2LyricPalette.controlRightInset +
                UiV2LyricPalette.controlWidth +
                UiV2LyricPalette.cursorControlGap,
            top: y,
            height: 1,
            child: ColoredBox(color: colors.cursorLine),
          ),
        ],
      );
    }
    final height = rect.height + UiV2LyricPalette.blockVerticalPadding * 2;
    return Stack(
      children: [
        Positioned(
          key: const ValueKey('lyrics-selection-block'),
          left: UiV2LyricPalette.blockInset,
          right: UiV2LyricPalette.blockInset,
          top: rect.center.dy - height / 2,
          height: height,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.blockFill,
              borderRadius: BorderRadius.circular(UiV2LyricPalette.blockRadius),
            ),
          ),
        ),
      ],
    );
  }

  /// 选中行「游标线 / 三角 / 时间」共用的 y
  ///
  /// 参考图实测：这条线在整行（圆角块）高度的约 70% 处——文字在线上方，
  /// 线落在文字与下一条歌词之间的空档中间，看起来才是"这一行的中心线"，
  /// 而不是贴着字底或贴到行底。
  double _selectionLineY(Rect rect) {
    final blockHeight =
        rect.height + UiV2LyricPalette.blockVerticalPadding * 2;
    final blockTop = rect.center.dy - blockHeight / 2;
    return blockTop + blockHeight * UiV2LyricPalette.cursorLineFraction;
  }

  /// 前景层：播放三角 + 行尾时间（与游标线/块同一垂直中心）
  Widget _selectionControls(
    BuildContext context,
    LyricSelectionDetails details,
    UiV2LyricStyle colors,
  ) {
    final centerY = details.isDragging
        ? _selectionLineY(details.lineRect)
        : details.lineRect.center.dy;
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          right: UiV2LyricPalette.controlRightInset,
          top: centerY - 9,
          height: 18,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: details.onTap,
                behavior: HitTestBehavior.opaque,
                child: CustomPaint(
                  size: const Size(9, 11),
                  painter: _PlayTrianglePainter(colors.control),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                formatLyricClock(details.line.seekPosition),
                style: TextStyle(
                  fontFamily: kFontBody,
                  fontFamilyFallback: kLyricFontFallback,
                  fontSize: 11,
                  height: 1,
                  color: colors.control,
                  decoration: TextDecoration.none,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 空态：来源没给歌词
  Widget _emptyState(BuildContext context) {
    final t = UiV2Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(UiV2Spacing.s5),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          UiV2Icon(UiV2Icons.lyrics, size: 40, color: t.textMute),
          const SizedBox(height: UiV2Spacing.s2),
          Text(
            '这首歌的来源没有提供歌词',
            style: UiV2Text.emptyTitle.copyWith(color: t.text),
          ),
          const SizedBox(height: UiV2Spacing.s2),
          Text(
            '当前音乐源没有返回歌词；本地扫描的曲目会读取同名的 .lrc 文件。',
            textAlign: TextAlign.center,
            style: UiV2Text.hint.copyWith(color: t.textDim),
          ),
        ],
      ),
    );
  }
}

/// 播放三角：自己画，避免依赖图标字体（图标字体缺失时会变成方块）
class _PlayTrianglePainter extends CustomPainter {
  const _PlayTrianglePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, size.height / 2)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PlayTrianglePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// 把 Riverpod 的播放进度/播放态适配成 `LyricProgressSource`
///
/// 控制器自己在播放中逐帧采样 [position]，所以正常推进时不需要每帧发事件；
/// 只有「位置跳变」（seek）与「播放态变化」才通知控制器重新采样。
class _LyricProgressAdapter implements LyricProgressSource {
  final StreamController<void> _changes = StreamController<void>.broadcast();
  Duration _position = Duration.zero;
  bool _advancing = false;

  @override
  Duration get position => _position;

  @override
  bool get isAdvancing => _advancing;

  @override
  Stream<void> get changes => _changes.stream;

  /// 更新进度；跳变（>1.2s）视为 seek，立刻通知控制器
  void updatePosition(Duration next) {
    final delta = (next - _position).inMilliseconds.abs();
    final jumped = delta > 1200;
    _position = next;
    if (jumped && !_changes.isClosed) _changes.add(null);
  }

  /// 更新播放态；变化即通知（暂停/继续都要重算活动行）
  void updateAdvancing(bool next) {
    if (next == _advancing) return;
    _advancing = next;
    if (!_changes.isClosed) _changes.add(null);
  }

  /// 释放事件流
  void dispose() => _changes.close();
}

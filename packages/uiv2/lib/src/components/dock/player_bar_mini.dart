/// 迷你唱片播放条（参考图二，仅窄屏）。
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/icons.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../providers/providers.dart';
import '../captcha_sheet.dart';
import 'dock_style.dart';
import '../now_playing_flow.dart';
import '../rows.dart';
import '../sheets.dart';

/// 迷你播放条：高 45、四角统一圆角 22.5；黑胶唱片 44（奶白 29）；进度环 23.5 / 线宽 1.6 / 三角 7；
/// 队列按钮 17，两按钮间距 20，右侧留白 20。
class UiV2MiniPlayerBar extends ConsumerWidget {
  /// 布局档位（保留统一签名；迷你条仅窄屏使用）
  final bool wide;

  /// 是否平板口径（保留统一签名）
  final bool tablet;

  /// 是否消费底部安全区（Dock 统一处理）
  final bool applyBottomSafeArea;

  /// 是否为播放页过渡克隆层
  final bool clone;

  /// 构造迷你播放条
  const UiV2MiniPlayerBar({
    super.key,
    required this.wide,
    required this.tablet,
    this.applyBottomSafeArea = true,
    this.clone = false,
  });

  /// 根节点 key（取矩形做 morph）
  static final GlobalKey barKey = GlobalKey(debugLabel: 'uiV2MiniPlayerBar');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!clone) {
      ref.listen(pendingCaptchaProvider, (previous, next) {
        if (previous != null || next == null) return;
        showUiV2CaptchaSheet(
          context,
          challenge: next.challenge,
          onSubmit: (code) =>
              ref.read(playbackControllerProvider).submitCaptcha(code),
          onRefresh: () => ref.read(playbackControllerProvider).refreshCaptcha(),
          onCancel: () => ref.read(playbackControllerProvider).cancelCaptcha(),
        );
      });
    }
    final t = UiV2Theme.of(context);
    final hasTrack = ref.read(currentTrackIdProvider) != null;
    final flow = ref.read(nowPlayingFlowProvider);
    void captureBarRect() {
      final box = barKey.currentContext?.findRenderObject();
      if (box is RenderBox) {
        flow.barRect = box.localToGlobal(Offset.zero) & box.size;
      }
    }

    return GestureDetector(
      key: clone ? null : barKey,
      behavior: HitTestBehavior.translucent,
      onTap: hasTrack
          ? () {
              captureBarRect();
              ref.read(nowPlayingProvider.notifier).open();
            }
          : null,
      onVerticalDragStart: hasTrack
          ? (_) {
              captureBarRect();
              flow.beginDrag();
            }
          : null,
      onVerticalDragUpdate: hasTrack
          ? (d) => flow.dragBy(
                d.primaryDelta ?? 0,
                MediaQuery.sizeOf(context).height * 0.55,
              )
          : null,
      onVerticalDragEnd: hasTrack
          ? (d) {
              final opened = flow.endDrag(d.velocity.pixelsPerSecond.dy);
              final notifier = ref.read(nowPlayingProvider.notifier);
              opened ? notifier.open() : notifier.close();
            }
          : null,
      child: Container(
        height: uiV2DockPlayerHeight(UiV2DockStyle.mini),
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          // 播放区背景改为不透明（配合底部蒙层，避免列表内容透出）。
          color: t.surface2,
          // 参考图播放条无描边：只靠半透明底与阴影区分边界。
          borderRadius:
              BorderRadius.circular(uiV2DockBarRadius(UiV2DockStyle.mini)),
          boxShadow: t.shadow2,
        ),
        child: Row(
          children: [
            const _VinylDisc(),
            const SizedBox(width: 10),
            const Expanded(child: _MiniMarquee()),
            // 文字滚动区与播放按钮之间留白，避免长标题滚动时贴到按钮上。
            const SizedBox(width: 12),
            _MiniPlayRing(hasTrack: hasTrack),
            const SizedBox(width: 20),
            UiV2IconButton(
              key: const ValueKey('player_queue'),
              icon: UiV2Icons.queue,
              semanticLabel: '播放队列',
              size: 20,
              iconSize: 17,
              color: t.text,
              onTap: () => showQueueSheet(context),
            ),
          ],
        ),
      ),
    );
  }
}

/// 黑胶唱片：外径 39 的黑环 + 内嵌 26 的专辑封面（无曲目时走封面统一占位音符）。
class _VinylDisc extends ConsumerWidget {
  const _VinylDisc();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = UiV2Theme.of(context);
    final song = ref.watch(currentSongProvider);
    final meta = song == null ? null : ref.watch(catalogTracksProvider)[song.id];
    final cover = song == null
        ? null
        : resolveSongCover(ref, song, catalogCover: meta?.cover);
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF0E0F11),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      alignment: Alignment.center,
      child: (cover == null || cover.isEmpty)
          ? Container(
              width: 29,
              height: 29,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: t.surface3,
              ),
              alignment: Alignment.center,
              child: UiV2Icon(UiV2Icons.note, size: 14, color: t.textMute),
            )
          : UiV2Cover(
              source: cover,
              size: 29,
              radius: 999,
              sourceId: song?.sourceId,
            ),
    );
  }
}

/// 曲名滚动区：歌手 - 歌曲名 单行显示；超宽时循环滚动，左右边缘渐隐。
class _MiniMarquee extends ConsumerWidget {
  const _MiniMarquee();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = UiV2Theme.of(context);
    final song = ref.watch(currentSongProvider);
    final title = song?.title ?? '未在播放';
    final artist = song?.artist.trim() ?? '';
    // 有歌手时拼成「歌手 - 歌曲名」，否则只显示歌名/占位。
    final text = artist.isEmpty ? title : '$artist - $title';
    return Align(
      alignment: Alignment.centerLeft,
      child: _ScrollingText(
        text: text,
        style: UiV2Text.trackTitle.copyWith(fontSize: 13, color: t.textDim),
      ),
    );
  }
}

/// 单行文字：放得下时静态显示；放不下时循环滚动，两端做轻微渐隐。
///
/// 滚动速度约 32px/s，并夹在 3–20 秒一圈之间，避免极长/极短文本速度突变。
class _ScrollingText extends StatefulWidget {
  const _ScrollingText({required this.text, required this.style});

  final String text;
  final TextStyle style;

  @override
  State<_ScrollingText> createState() => _ScrollingTextState();
}

class _ScrollingTextState extends State<_ScrollingText>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  /// 两段文本之间的空隙（循环时用来分隔首尾）。
  static const double _gap = 48;

  /// 目标滚动速度（逻辑像素 / 秒）。
  static const double _speed = 32;

  double _measure(String text, TextStyle style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    return painter.width;
  }

  void _ensureController(Duration duration) {
    final c = _controller ??= AnimationController(vsync: this, duration: duration);
    if (c.duration != duration) c.duration = duration;
    if (!c.isAnimating) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !(c.isAnimating)) c.repeat();
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  /// 左右各约 6% 的透明渐隐，中间保持不透明。
  Widget _faded(Widget child) => ShaderMask(
        shaderCallback: (rect) => const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Color(0x00000000),
            Color(0xFF000000),
            Color(0xFF000000),
            Color(0x00000000),
          ],
          stops: [0.0, 0.06, 0.94, 1.0],
        ).createShader(rect),
        blendMode: BlendMode.dstIn,
        child: child,
      );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final scaler = MediaQuery.textScalerOf(context);
        final textW = _measure(widget.text, widget.style, scaler);
        // 留 16px 安全余量：TextPainter 实测宽度可能比真正绘制略窄（字体回退/字形微调），
        // 贴近边界时容易把末字裁掉，宁可让它滚动。
        if (textW <= maxW - 16 || maxW <= 0) {
          final c = _controller;
          if (c != null && c.isAnimating) c.stop();
          // 放得下时直接整段显示，不做渐隐，避免遮住末尾文字。
          return Text(
            widget.text,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.clip,
            style: widget.style,
          );
        }
        final distance = textW + _gap;
        final ms = (distance / _speed * 1000).round().clamp(3000, 20000);
        _ensureController(Duration(milliseconds: ms));
        final controller = _controller!;
        return ClipRect(
          child: _faded(
            AnimatedBuilder(
              animation: controller,
              builder: (context, _) {
                final dx = -controller.value * distance;
                return OverflowBox(
                  alignment: Alignment.centerLeft,
                  maxWidth: double.infinity,
                  child: Transform.translate(
                    offset: Offset(dx, 0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(widget.text,
                            maxLines: 1,
                            softWrap: false,
                            style: widget.style),
                        const SizedBox(width: _gap),
                        Text(widget.text,
                            maxLines: 1,
                            softWrap: false,
                            style: widget.style),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// 进度环 + 播放三角（外径 23.5，线宽 1.6）
class _MiniPlayRing extends ConsumerWidget {
  final bool hasTrack;
  const _MiniPlayRing({required this.hasTrack});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = UiV2Theme.of(context);
    final playing = ref.watch(isPlayingProvider);
    final position = ref.watch(positionProvider);
    final duration = ref.watch(durationProvider);
    final ratio = duration.inMilliseconds <= 0
        ? 0.0
        : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
    return GestureDetector(
      key: const ValueKey('transport_play'),
      behavior: HitTestBehavior.opaque,
      onTap: hasTrack
          ? () => ref.read(playbackControllerProvider).toggle()
          : null,
      child: Opacity(
        opacity: hasTrack ? 1 : 0.4,
        child: SizedBox(
          width: 23.5,
          height: 23.5,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: const Size(23.5, 23.5),
                painter: _RingPainter(
                  ratio: ratio,
                  track: t.surface3,
                  progress: t.text,
                ),
              ),
              UiV2Icon(
                playing ? UiV2Icons.pause : UiV2Icons.play,
                size: 7,
                color: t.text,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 圆环进度画笔
class _RingPainter extends CustomPainter {
  final double ratio;
  final Color track;
  final Color progress;

  const _RingPainter({
    required this.ratio,
    required this.track,
    required this.progress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 1.6;
    final center = size.center(Offset.zero);
    final radius = (size.width - stroke) / 2;
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    final progPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = progress;
    canvas.drawCircle(center, radius, trackPaint);
    if (ratio > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * ratio,
        false,
        progPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.ratio != ratio || old.track != track || old.progress != progress;
}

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
import '../now_playing_flow.dart';
import '../rows.dart';
import '../sheets.dart';

/// 迷你播放条：高 42、圆角 14/18；黑胶唱片 39（奶白 26）；进度环 21 / 线宽 1.6 / 三角 9；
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
        height: 42,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: t.surface2.withValues(alpha: 0.92),
          border: Border.all(color: t.line),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(14),
            topRight: Radius.circular(14),
            bottomLeft: Radius.circular(18),
            bottomRight: Radius.circular(18),
          ),
          boxShadow: t.shadow2,
        ),
        child: Row(
          children: [
            const _VinylDisc(),
            const SizedBox(width: 10),
            const Expanded(child: _MiniMarquee()),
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
      width: 39,
      height: 39,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF0E0F11),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      alignment: Alignment.center,
      child: (cover == null || cover.isEmpty)
          ? Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: t.surface3,
              ),
              alignment: Alignment.center,
              child: UiV2Icon(UiV2Icons.note, size: 14, color: t.textMute),
            )
          : UiV2Cover(
              source: cover,
              size: 26,
              radius: 999,
              sourceId: song?.sourceId,
            ),
    );
  }
}

/// 曲名滚动区（单行裁切）
class _MiniMarquee extends ConsumerWidget {
  const _MiniMarquee();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = UiV2Theme.of(context);
    final song = ref.watch(currentSongProvider);
    return Align(
      alignment: Alignment.centerLeft,
      child: Text(
        song?.title ?? '未在播放',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: UiV2Text.trackTitle.copyWith(fontSize: 13, color: t.textDim),
      ),
    );
  }
}

/// 进度环 + 播放三角（外径 21，线宽 1.6）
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
          width: 21,
          height: 21,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: const Size(21, 21),
                painter: _RingPainter(
                  ratio: ratio,
                  track: t.surface3,
                  progress: t.text,
                ),
              ),
              UiV2Icon(
                playing ? UiV2Icons.pause : UiV2Icons.play,
                size: 9,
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

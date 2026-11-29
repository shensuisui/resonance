/// 胶囊悬浮播放条（参考图一，仅窄屏）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/icons.dart';
import '../../design/motion.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../providers/providers.dart';
import '../captcha_sheet.dart';
import '../now_playing_flow.dart';
import '../rows.dart';

/// 胶囊悬浮播放条：高 55、上圆角 22 / 下圆角 6、封面 43、三键 33（图标 16）。
class UiV2CapsulePlayerBar extends ConsumerWidget {
  /// 布局档位（保留统一签名；胶囊仅窄屏使用）
  final bool wide;

  /// 是否平板口径（保留统一签名）
  final bool tablet;

  /// 是否消费底部安全区（Dock 统一处理，这里一般为 false）
  final bool applyBottomSafeArea;

  /// 是否为播放页过渡克隆层
  final bool clone;

  /// 构造胶囊播放条
  const UiV2CapsulePlayerBar({
    super.key,
    required this.wide,
    required this.tablet,
    this.applyBottomSafeArea = true,
    this.clone = false,
  });

  /// 播放条根节点 key（取矩形做 morph）
  static final GlobalKey barKey = GlobalKey(debugLabel: 'uiV2CapsulePlayerBar');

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
        height: 55,
        padding: const EdgeInsets.only(left: 11, right: 8),
        decoration: BoxDecoration(
          color: t.surface2,
          border: Border.all(color: t.line),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(22),
            topRight: Radius.circular(22),
            bottomLeft: Radius.circular(6),
            bottomRight: Radius.circular(6),
          ),
          boxShadow: t.shadow2,
        ),
        child: Row(
          children: [
            const Expanded(child: _CapsuleInfo()),
            const SizedBox(width: 8),
            _CapsuleTransport(hasTrack: hasTrack),
          ],
        ),
      ),
    );
  }
}

/// 封面 + 曲名/艺人
class _CapsuleInfo extends ConsumerWidget {
  const _CapsuleInfo();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = UiV2Theme.of(context);
    final song = ref.watch(currentSongProvider);
    final meta = song == null ? null : ref.watch(catalogTracksProvider)[song.id];
    final cover =
        song == null ? null : resolveSongCover(ref, song, catalogCover: meta?.cover);
    return Row(
      children: [
        UiV2Pressable(
          onTap: song == null
              ? null
              : () => ref.read(nowPlayingProvider.notifier).open(),
          pressedScale: 1,
          child: UiV2Cover(
            source: cover,
            size: 43,
            radius: 999,
            sourceId: song?.sourceId,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                song?.title ?? '未在播放',
                style: UiV2Text.trackTitle.copyWith(fontSize: 12, color: t.text),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                song?.artist ?? '选择一首歌曲开始',
                style: UiV2Text.trackArtist.copyWith(fontSize: 10, color: t.textDim),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 传输组：上一曲 / 播放 / 下一曲（33 圆键，图标 16）
class _CapsuleTransport extends ConsumerWidget {
  final bool hasTrack;
  const _CapsuleTransport({required this.hasTrack});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = UiV2Theme.of(context);
    final playing = ref.watch(isPlayingProvider);
    final controller = ref.read(playbackControllerProvider);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _CapsuleRoundButton(
          key: const ValueKey('transport_prev'),
          icon: UiV2Icons.prev,
          semanticLabel: '上一首',
          background: Colors.black.withValues(alpha: 0.14),
          foreground: t.text,
          onTap: hasTrack ? controller.previous : null,
        ),
        const SizedBox(width: 8),
        UiV2Pressable(
          key: const ValueKey('transport_play'),
          onTap: hasTrack ? controller.toggle : null,
          pressedScale: 0.95,
          enabled: hasTrack,
          child: Container(
            width: 33,
            height: 33,
            decoration: BoxDecoration(
              color: t.accent,
              borderRadius: UiV2Radii.brPill,
            ),
            alignment: Alignment.center,
            child: UiV2Icon(
              playing ? UiV2Icons.pause : UiV2Icons.play,
              size: 16,
              color: t.accentInk,
            ),
          ),
        ),
        const SizedBox(width: 8),
        _CapsuleRoundButton(
          key: const ValueKey('transport_next'),
          icon: UiV2Icons.next,
          semanticLabel: '下一首',
          background: Colors.black.withValues(alpha: 0.14),
          foreground: t.text,
          onTap: hasTrack ? controller.next : null,
        ),
      ],
    );
  }
}

/// 圆形图标按钮（33）
class _CapsuleRoundButton extends StatelessWidget {
  final String icon;
  final String semanticLabel;
  final Color background;
  final Color foreground;
  final VoidCallback? onTap;

  const _CapsuleRoundButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.background,
    required this.foreground,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return UiV2Pressable(
      onTap: onTap,
      enabled: onTap != null,
      radius: UiV2Radii.brPill,
      hoverColor: Colors.black.withValues(alpha: 0.06),
      child: Opacity(
        opacity: onTap == null ? 0.4 : 1,
        child: Container(
          width: 33,
          height: 33,
          decoration: BoxDecoration(
            color: background,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: UiV2Icon(icon, size: 16, color: foreground),
        ),
      ),
    );
  }
}

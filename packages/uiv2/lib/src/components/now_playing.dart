/// 沉浸播放页（.nowplaying）—— 大封面 / 歌词舞台 + 信息与控件面板。
///
/// 断点行为：≤1023 单列纵向居中；≥1024 两列（封面 ｜ 面板），封面宽度上限 420。
/// 打开歌词后：窄屏歌词取代封面并铺满剩余空间，宽屏变成「左信息/控制、右歌词」。
/// 收起交互：顶部下箭头或下滑手势；Escape 亦可（Flutter 侧由 PopScope 处理）。
library;

import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/catalog.dart';
import '../design/icons.dart';
import '../design/network_image.dart';
import '../design/now_playing_mask.dart';
import '../design/tokens.dart';
import '../design/typography.dart';
import '../providers/providers.dart';
import 'dock/bottom_dock.dart';
import 'dock/dock_style.dart';
import 'now_playing_flow.dart';
import 'now_playing_lyrics.dart';
import 'player_bar.dart';
import 'rows.dart';
import 'sheets.dart';

/// 沉浸播放页外壳（含展开/收起动画）
class UiV2NowPlayingOverlay extends ConsumerStatefulWidget {
  /// 构造覆盖层
  const UiV2NowPlayingOverlay({super.key});

  @override
  ConsumerState<UiV2NowPlayingOverlay> createState() =>
      _UiV2NowPlayingOverlayState();
}

class _UiV2NowPlayingOverlayState extends ConsumerState<UiV2NowPlayingOverlay>
    with SingleTickerProviderStateMixin {
  late final NowPlayingFlow _flow = ref.read(nowPlayingFlowProvider);

  @override
  void initState() {
    super.initState();
    _flow.attach(this);
    _flow.setValue(ref.read(nowPlayingProvider) ? 1 : 0);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(nowPlayingProvider, (previous, next) {
      if (_flow.dragging) return;
      next ? _flow.open() : _flow.close();
    });

    return ListenableBuilder(
      listenable: _flow,
      builder: (context, _) {
        final v = _flow.value;
        final open = ref.read(nowPlayingProvider);
        if (v <= 0 && !open) return const SizedBox.shrink();
        final size = MediaQuery.sizeOf(context);
        final t = UiV2Theme.of(context);
        final dockStyle = ref.watch(dockStyleProvider);
        final loaded = ref.watch(currentSongProvider) != null;
        final bar =
            _flow.barRect ??
            Rect.fromLTRB(
              0,
              size.height - UiV2Metrics.playerBarHeight,
              size.width,
              size.height,
            );
        // 卡片只向上长高 + 底边跟着 Tab 让位向下；不对内容做缩放
        final top = bar.top * (1 - v);
        final bottom = bar.bottom + (size.height - bar.bottom) * v;
        // 起始圆角取播放条自身圆角（胶囊 22 / 迷你 21 / 经典 0）：
        // 展开一开始卡片必须与真实条同形，否则第一帧圆角会跳。
        final baseRadius = uiV2DockBarRadius(dockStyle);
        // 圆角：上圆角 0–18% 涨到 28，82% 之后收回到 0；底部保持直角
        final topRadius = v < 0.18
            ? baseRadius + (28.0 - baseRadius) * (v / 0.18)
            : (v < 0.82 ? 28.0 : 28.0 * (1 - (v - 0.82) / 0.18));
        // 宽度：0–30% 内从播放条矩形对称撑开到整屏（左右各让出 bar.left/right 的余量）
        final horizT = (v / 0.30).clamp(0.0, 1.0);
        final cardLeft = bar.left * (1 - horizT);
        final cardRight = (size.width - bar.right) * (1 - horizT);
        // 播放条克隆完整到 10%，10–35% 淡出；播放页同窗口淡入，且页面在上层
        final cloneAlpha = 1 - ((v - 0.10) / 0.25).clamp(0.0, 1.0);
        final pageAlpha = loaded ? ((v - 0.10) / 0.25).clamp(0.0, 1.0) : 0.0;

        return Positioned.fill(
          child: Stack(
            children: [
              // 背景只模糊卡片上方；底部 Tab 与系统导航栏保持清晰
              // 始终占位，避免 v 跨过 0/1 时增删 child 中断拖动。
              Positioned(
                key: const ValueKey('np_background'),
                left: 0,
                right: 0,
                top: 0,
                // 多盖一个 topRadius：卡片上圆角挖掉的缺口也要被模糊，
                // 否则缺口里露出未模糊的内容，视觉上就是那道亮楔形。
                // 多出来的部分落在不透明卡片之下，看不见；矩形裁切保持不变。
                height: top <= 0 ? 0 : top + topRadius,
                child: ClipRect(
                  // BackdropFilter 是图像滤镜层，必须显式裁切；
                  // 只靠 Positioned.height 会把底部 Tab/系统栏也一起模糊。
                  clipBehavior: Clip.hardEdge,
                  child: IgnorePointer(
                    // 强度口径集中在 design/now_playing_mask.dart：
                    // 0→15% 渐入、15%~85% 保持、85%→100% 淡出，收起更弱更早退。
                    // 方向切换（拖到一半松手回弹）时开/收峰值差 40%，
                    // 直接切会一帧内从 18 跳到 10.8，所以插 150ms 插值过渡。
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(end: _flow.closing ? 1 : 0),
                      duration: const Duration(milliseconds: 150),
                      curve: Curves.easeOut,
                      builder: (context, closeBlend, _) {
                        final mask = uiV2NowPlayingMaskVisual(
                          v,
                          closeBlend: closeBlend,
                        );
                        return BackdropFilter(
                          filter: ImageFilter.blur(
                            sigmaX: mask.sigma,
                            sigmaY: mask.sigma,
                          ),
                          child: ColoredBox(
                            color: Colors.black.withValues(alpha: mask.alpha),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
              Positioned(
                key: const ValueKey('np_card'),
                left: cardLeft,
                right: cardRight,
                top: top,
                height: bottom - top,
                child: ClipRRect(
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(topRadius),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(
                        color: Color.lerp(t.surface, t.bg, v.clamp(0.0, 1.0))!,
                      ),
                      // 骨架固定占位（在克隆层之下）；数据未就绪时显示
                      IgnorePointer(
                        child: Opacity(
                          opacity: loaded ? 0 : 1,
                          child: OverflowBox(
                            alignment: Alignment.topCenter,
                            minHeight: 0,
                            maxHeight: size.height,
                            child: SizedBox(
                              width: size.width,
                              height: size.height,
                              child: _NowPlayingSkeleton(progress: v),
                            ),
                          ),
                        ),
                      ),
                      // 播放条克隆：贴卡片顶部，0–10% 完整，10–35% 淡出
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        height: uiV2DockPlayerHeight(dockStyle),
                        child: IgnorePointer(
                          child: Opacity(
                            opacity: cloneAlpha,
                            child: uiV2DockCloneBar(dockStyle),
                          ),
                        ),
                      ),
                      // 播放页在上层：10–35% 淡入并盖住播放条
                      // 注意不要包 IgnorePointer：播放页自己的下滑关闭手势要保留。
                      Opacity(
                        opacity: pageAlpha,
                        child: OverflowBox(
                          alignment: Alignment.topCenter,
                          minHeight: 0,
                          maxHeight: size.height,
                          child: SizedBox(
                            width: size.width,
                            height: size.height,
                            child: const UiV2NowPlayingScreen(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 播放页骨架（仅数据未就绪时显示）
class _NowPlayingSkeleton extends StatelessWidget {
  final double progress;
  const _NowPlayingSkeleton({required this.progress});

  @override
  Widget build(BuildContext context) {
    final t = UiV2Theme.of(context);
    Widget box(double w, double h, {double r = 8}) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: t.surface3.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(r),
      ),
    );
    return ColoredBox(
      color: t.bg,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: t.surface3.withValues(alpha: 0.55),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '正在播放',
                    style: UiV2Text.topBarTitle.copyWith(color: t.textDim),
                  ),
                  const Spacer(),
                  box(36, 36, r: 10),
                  const SizedBox(width: 8),
                  box(36, 36, r: 10),
                ],
              ),
              const SizedBox(height: 28),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, c) {
                    final side = c.maxWidth.clamp(0.0, c.maxHeight);
                    return Align(
                      alignment: Alignment.topCenter,
                      child: Container(
                        width: side,
                        height: side,
                        decoration: BoxDecoration(
                          color: t.surface2,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        alignment: Alignment.center,
                        child: UiV2Icon(
                          UiV2Icons.note,
                          size: side * 0.16,
                          color: t.textMute,
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 28),
              Align(alignment: Alignment.centerLeft, child: box(220, 22)),
              const SizedBox(height: 10),
              Align(alignment: Alignment.centerLeft, child: box(150, 16)),
              const SizedBox(height: 26),
              box(double.infinity, 4, r: 2),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  box(56, 56, r: 28),
                  box(72, 72, r: 36),
                  box(56, 56, r: 28),
                ],
              ),
              const SizedBox(height: 18),
            ],
          ),
        ),
      ),
    );
  }
}

/// 沉浸播放页内容
class UiV2NowPlayingScreen extends ConsumerWidget {
  /// 构造内容
  const UiV2NowPlayingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = UiV2Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final gutter = _gutterFor(width);
    final song = ref.watch(currentSongProvider);
    final meta = song == null
        ? null
        : ref.watch(catalogTracksProvider)[song.id];
    final cover = song == null
        ? null
        : resolveSongCover(ref, song, catalogCover: meta?.cover);
    // 打开歌词时歌词区要能贴到屏幕边（圆角块只内缩 11pt），
    // 所以整页左右留白让给歌词，顶栏单独补回来。
    final lyricsOpen = ref.watch(lyricsOpenProvider) && song != null;

    return Material(
      color: t.bg,
      child: GestureDetector(
        // 下滑收起：跟手进度；起手在可滚动区域内时子滚动会赢下竞技场，不抢
        onVerticalDragStart: (_) =>
            ref.read(nowPlayingFlowProvider).beginDrag(),
        onVerticalDragUpdate: (details) {
          ref
              .read(nowPlayingFlowProvider)
              .dragBy(
                details.primaryDelta ?? 0,
                MediaQuery.sizeOf(context).height * 0.6,
              );
        },
        onVerticalDragEnd: (details) {
          final opened = ref
              .read(nowPlayingFlowProvider)
              .endDrag(details.primaryVelocity ?? 0, fromPage: true);
          if (!opened) ref.read(nowPlayingProvider.notifier).close();
        },
        onVerticalDragCancel: () {
          ref.read(nowPlayingFlowProvider).cancelDrag();
        },
        child: Stack(
          children: [
            // 背景：封面放大 + 模糊 + 暗化渐变
            Positioned.fill(
              child: _Background(
                cover: cover,
                tokens: t,
                headers: uiV2ImageHeadersFor(ref, song?.sourceId),
              ),
            ),
            Positioned.fill(
              child: SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: UiV2Metrics.nowPlayingMax,
                    ),
                    child: Padding(
                      // 底部除了安全域再留一点间距：工具行（歌词/队列/睡眠/设备）
                      // 紧贴屏幕下缘很难看（用户指出）
                      padding: EdgeInsets.fromLTRB(
                        lyricsOpen ? 0 : gutter,
                        0,
                        lyricsOpen ? 0 : gutter,
                        UiV2Spacing.s4,
                      ),
                      child: Column(
                        children: [
                          Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: lyricsOpen ? gutter : 0,
                            ),
                            child: const _TopRow(),
                          ),
                          Expanded(
                            child: width >= UiV2Breakpoints.desktop
                                ? _WideBody(gutter: gutter)
                                : _CompactBody(gutter: gutter),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 页面左右留白（--gutter：16 / 24 / 32 / 40）
  static double _gutterFor(double width) {
    if (width >= UiV2Breakpoints.large) return 40;
    if (width >= UiV2Breakpoints.desktop) return 32;
    if (width >= UiV2Breakpoints.wide) return 24;
    return 16;
  }
}

/// 背景层（.np__bg）
class _Background extends StatelessWidget {
  final String? cover;

  /// 图片请求头
  final Map<String, String> headers;
  final UiV2Tokens tokens;

  const _Background({
    required this.cover,
    required this.tokens,
    this.headers = const <String, String>{},
  });

  /// 该曲目来源的图片请求头（枫叶需要 referer）

  @override
  Widget build(BuildContext context) {
    final hasCover = cover != null && cover!.isNotEmpty;
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasCover)
            Opacity(
              opacity: tokens.isDark ? 0.5 : 0.32,
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 48, sigmaY: 48),
                child: Transform.scale(
                  scale: 1.25,
                  child: cover!.startsWith('assets/')
                      ? Image.asset(cover!, fit: BoxFit.cover)
                      : UiV2NetworkImage(url: cover!, headers: headers),
                ),
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: tokens.isDark
                    ? [tokens.scrim2, tokens.scrim, tokens.bg]
                    : [
                        tokens.bg.withValues(alpha: 0.7),
                        tokens.bg.withValues(alpha: 0.92),
                        tokens.bg,
                      ],
                stops: tokens.isDark ? const [0, 0.4, 1] : const [0, 0.45, 1],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 播放页顶部「正在播放」下面那一行
///
/// 用户要求这里显示**播放队列的名字**（默认1 / 最近播放 / 我喜欢的音乐…），
/// 这样一眼能看出"当前这轮播放属于哪个队列"；有睡眠倒计时时并列显示。
/// 没有队列（还没播过任何东西）才退回占位符。
String nowPlayingContextLine({
  required bool pending,
  required String queueTitle,
  required bool hasQueue,
  required Duration? sleep,
}) {
  if (pending) return '准备播放中';
  final parts = <String>[
    if (hasQueue && queueTitle.isNotEmpty) queueTitle,
    if (sleep != null) '睡眠 ' + formatDuration(sleep.inSeconds),
  ];
  return parts.isEmpty ? '—' : parts.join(' · ');
}

/// 顶部行（.np__top）：收起、上下文、更多
class _TopRow extends ConsumerWidget {
  const _TopRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = UiV2Theme.of(context);
    final song = ref.watch(currentSongProvider);
    final pending = ref.watch(pendingProvider) != null;
    final sleep = ref.watch(sleepTimerProvider);

    final contextLine = nowPlayingContextLine(
      pending: pending,
      queueTitle: ref.watch(queueProvider).title,
      hasQueue: !ref.watch(queueProvider).isEmpty,
      sleep: sleep,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: UiV2Spacing.s3),
      child: Row(
        children: [
          UiV2IconButton(
            key: const ValueKey('np_close'),
            icon: UiV2Icons.chevronDown,
            semanticLabel: '收起播放页',
            onTap: () => ref.read(nowPlayingProvider.notifier).close(),
          ),
          Expanded(
            child: Column(
              children: [
                Text(
                  '正在播放',
                  style: UiV2Text.capsLabelSmall.copyWith(color: t.textDim),
                ),
                Text(
                  contextLine,
                  style: UiV2Text.buttonSmall.copyWith(color: t.text),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          UiV2IconButton(
            icon: UiV2Icons.more,
            semanticLabel: '更多操作',
            onTap: song == null
                ? () => showUiV2Toast(context, '先挑一首歌')
                : () => showTrackMenu(context),
          ),
        ],
      ),
    );
  }
}

/// 窄屏主体（≤1023）：舞台 + 面板纵向排列
///
/// **整页不滚**（用户要求）：以前是 SingleChildScrollView，手机上稍微一推就整页滑。
/// 现在按可用高度分配：面板先占它需要的高度，剩下的全给舞台（封面/歌词），
/// 舞台因此会自动缩成正方形而不会顶出去。
/// 极端情况（窗口被拉得很扁）用 FittedBox 等比缩小，也不再出现滚动条。
///
/// 打开歌词后：歌词**取代封面**，且不再塞进固定正方形——铺满「顶栏以下、
/// 面板以上」的剩余空间（用户明确要求，见 docs/features/playpage-lyrics.md §3.1）。
class _CompactBody extends ConsumerWidget {
  final double gutter;

  const _CompactBody({required this.gutter});

  /// 面板（标题/进度/主控/工具行）压紧后的高度上界
  ///
  /// 故意取比实际略大的值：宁可舞台小 2px，也不要因为估少了而溢出。
  static const double _panelEstimate = 252;

  /// 舞台的最小可用高度（再小就整体等比缩小）
  static const double _stageMin = 140;

  /// 中屏（768–1023）歌词列的最大宽度；再窄就整宽
  static const double _lyricsMaxWidth = 640;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyricsOpen =
        ref.watch(lyricsOpenProvider) && ref.watch(currentSongProvider) != null;
    if (lyricsOpen) return _lyricsLayout(MediaQuery.sizeOf(context).width);
    return LayoutBuilder(
      builder: (context, c) {
        final gap = UiV2Spacing.s3;
        final room = c.maxHeight - _panelEstimate - gap;
        if (room < _stageMin) {
          // 极端小窗：按"刚好放得下"的设计尺寸整体等比缩放（不会裁切、不会滚）
          final designHeight = _panelEstimate + _stageMin + gap;
          return FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: c.maxWidth,
              height: designHeight,
              child: _layout(c.maxWidth, _stageMin, gap),
            ),
          );
        }
        return _layout(c.maxWidth, math.min(c.maxWidth, room), gap);
      },
    );
  }

  /// 歌词打开：歌词铺满剩余空间 + 底部面板
  Widget _lyricsLayout(double width) {
    return Column(
      children: [
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: width >= UiV2Breakpoints.wide
                    ? _lyricsMaxWidth
                    : width,
              ),
              child: const NowPlayingLyricsView(),
            ),
          ),
        ),
        SizedBox(height: UiV2Spacing.s3),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: gutter),
          child: const _Panel(tight: true),
        ),
      ],
    );
  }

  /// 固定高度的两段式布局：舞台（正方形）+ 面板
  Widget _layout(double width, double stageSize, double gap) {
    return Column(
      children: [
        Expanded(
          child: Center(
            child: SizedBox(
              width: stageSize,
              height: stageSize,
              child: const _Stage(),
            ),
          ),
        ),
        SizedBox(height: gap),
        const _Panel(tight: true),
      ],
    );
  }
}

/// 宽屏主体（≥1024）：两列
///
/// 未开歌词：左封面、右信息面板；开歌词：左信息/控制、右歌词（用户要求，
/// 歌词不能居中单列）。封面在开歌词时让位。
class _WideBody extends ConsumerWidget {
  final double gutter;

  const _WideBody({required this.gutter});

  /// 歌词列最大宽度
  static const double _lyricsMaxWidth = 820;

  /// 封面最大边长
  static const double _coverMax = 420;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyricsOpen =
        ref.watch(lyricsOpenProvider) && ref.watch(currentSongProvider) != null;
    if (lyricsOpen) {
      return Row(
        children: [
          Expanded(
            flex: 4,
            child: SingleChildScrollView(child: const _Panel()),
          ),
          const SizedBox(width: UiV2Spacing.s8),
          Expanded(
            flex: 6,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: _lyricsMaxWidth),
                child: const NowPlayingLyricsView(horizontalPadding: 40),
              ),
            ),
          ),
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _coverMax),
              child: const AspectRatio(aspectRatio: 1, child: _Stage()),
            ),
          ),
        ),
        const SizedBox(width: UiV2Spacing.s8),
        Expanded(child: SingleChildScrollView(child: const _Panel())),
      ],
    );
  }
}

/// 舞台（.np__art）：封面与歌词共用同一个正方形盒子
class _Stage extends ConsumerStatefulWidget {
  const _Stage();

  @override
  ConsumerState<_Stage> createState() => _StageState();
}

class _StageState extends ConsumerState<_Stage> {
  @override
  Widget build(BuildContext context) {
    final t = UiV2Theme.of(context);
    final song = ref.watch(currentSongProvider);
    final pending = ref.watch(pendingProvider) != null;
    final meta = song == null
        ? null
        : ref.watch(catalogTracksProvider)[song.id];
    final cover = song == null
        ? null
        : resolveSongCover(ref, song, catalogCover: meta?.cover);
    return AspectRatio(
      aspectRatio: 1,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: t.surface2,
          borderRadius: UiV2Radii.brXl,
          boxShadow: t.shadow3,
        ),
        child: ClipRRect(
          borderRadius: UiV2Radii.brXl,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (cover != null && cover.isNotEmpty)
                cover.startsWith('assets/')
                    ? Image.asset(cover, fit: BoxFit.cover)
                    : UiV2NetworkImage(
                        url: cover,
                        headers: uiV2ImageHeadersFor(ref, song?.sourceId),
                      )
              else
                Center(
                  child: UiV2Icon(UiV2Icons.note, size: 56, color: t.textMute),
                ),
              // 无曲目时的引导文案（原型 .np__art-empty）
              if (song == null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: UiV2Spacing.s5,
                  child: Text(
                    '从首页或音乐库挑一首',
                    textAlign: TextAlign.center,
                    style: UiV2Text.hint.copyWith(color: t.textDim),
                  ),
                ),
              if (pending)
                Container(
                  color: const Color(0x8C060709),
                  alignment: Alignment.center,
                  child: UiV2Spinner(
                    trackColor: const Color(0x57FFFFFF),
                    color: const Color(0xFFFFFFFF),
                    size: 28,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 信息与控件面板（.np__panelcol）
class _Panel extends ConsumerWidget {
  /// 是否压紧（窄屏用：标题只留一行、各段间距收窄，把高度让给封面）
  final bool tight;

  const _Panel({this.tight = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = UiV2Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < UiV2Breakpoints.wide;
    final small = width < UiV2Breakpoints.wide;
    final song = ref.watch(currentSongProvider);
    final lyricsOpen = ref.watch(lyricsOpenProvider);
    final sleep = ref.watch(sleepTimerProvider);
    // 压紧模式（窄屏）：各段间距从 s5 收到 s3，标题只留一行
    final gap = tight ? UiV2Spacing.s3 : UiV2Spacing.s5;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    song?.title ?? '未在播放',
                    style: UiV2Text.npTitle.copyWith(color: t.text),
                    maxLines: tight ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    song?.artist ?? '从首页或音乐库挑一首',
                    style: UiV2Text.bodyDim.copyWith(color: t.textDim),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: UiV2Spacing.s4),
            _LikeToggle(song: song),
          ],
        ),
        SizedBox(height: gap),
        const UiV2ProgressBar(
          stacked: true,
          trackHeight: 24,
          barHeight: 5,
          thumbSize: 14,
        ),
        SizedBox(height: gap),
        UiV2Transport(buttonSize: 48, largePlay: true, spread: true),
        SizedBox(height: gap),
        Row(
          mainAxisAlignment: compact
              ? MainAxisAlignment.center
              : MainAxisAlignment.spaceBetween,
          children: [
            UiV2IconButton(
              key: const ValueKey('np_lyrics'),
              icon: UiV2Icons.lyrics,
              semanticLabel: lyricsOpen ? '收起歌词' : '歌词',
              pressed: lyricsOpen,
              onTap: song == null
                  ? () => showUiV2Toast(context, '先挑一首歌')
                  : () => ref.read(lyricsOpenProvider.notifier).toggle(),
            ),
            const SizedBox(width: UiV2Spacing.s2),
            UiV2IconButton(
              icon: UiV2Icons.queue,
              semanticLabel: '播放队列',
              onTap: () => showQueueSheet(context),
            ),
            const SizedBox(width: UiV2Spacing.s2),
            UiV2IconButton(
              key: const ValueKey('np_sleep'),
              icon: UiV2Icons.clock,
              semanticLabel: '睡眠定时器',
              pressed: sleep != null,
              onTap: () => showSleepSheet(context),
            ),
            const SizedBox(width: UiV2Spacing.s2),
            UiV2IconButton(
              icon: UiV2Icons.device,
              semanticLabel: '播放设备',
              onTap: () => showDeviceSheet(context),
            ),
            if (!small) ...[
              const SizedBox(width: UiV2Spacing.s2),
              _MuteToggle(),
              const SizedBox(width: UiV2Spacing.s2),
              const UiV2VolumeSlider(),
            ],
          ],
        ),
      ],
    );
  }
}

/// 沉浸页爱心
class _LikeToggle extends ConsumerWidget {
  /// 当前曲目（null 表示未在播放 → 按钮禁用）
  final Song? song;

  /// 构造收藏按钮
  const _LikeToggle({required this.song});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = UiV2Theme.of(context);
    final liked = ref.watch(likedProvider);
    final key = song?.globalKey;
    final isLiked = key != null && liked.any((r) => r.songKey == key);
    return UiV2IconButton(
      icon: isLiked ? UiV2Icons.heartFill : UiV2Icons.heart,
      semanticLabel: isLiked ? '取消喜欢' : '喜欢',
      color: isLiked ? t.accent : t.textDim,
      disabled: song == null,
      onTap: song == null
          ? null
          : () async {
              final target = song;
              if (target == null) return;
              await ref.read(likedProvider.notifier).toggle(target);
              if (context.mounted) {
                showUiV2Toast(
                  context,
                  isLiked ? '已从「我喜欢的音乐」移除' : '已加入「我喜欢的音乐」',
                );
              }
            },
    );
  }
}

/// 沉浸页静音键
class _MuteToggle extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final volume = ref.watch(volumeProvider);
    return UiV2IconButton(
      icon: volume.muted ? UiV2Icons.volumeMute : UiV2Icons.volume,
      semanticLabel: '静音',
      pressed: volume.muted,
      onTap: () async {
        await ref.read(volumeProvider.notifier).toggleMute();
        if (context.mounted) {
          final next = ref.read(volumeProvider);
          showUiV2Toast(
            context,
            next.muted ? '已静音' : '音量 ${(next.volume * 100).round()}%',
          );
        }
      },
    );
  }
}

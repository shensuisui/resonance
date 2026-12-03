/// 播放页展开时，卡片上方「背景模糊 + 压暗」蒙层的强度口径。
///
/// 蒙层在展开/收起两个方向共用峰值，但收起更弱、更早消失：
///   * 展开：v 0→15% 平滑渐入到峰值，15%~85% 保持，85%→100% 淡出；
///   * 收起：同一曲线整体乘 [uiV2NowPlayingMaskClosePeakScale]，
///     且从 [uiV2NowPlayingMaskCloseFadeOutStart] 就开始淡出。
///
/// 之所以两头要渐入/淡出：蒙层强度原本按 (1-v) 直接给满，动画第一帧就是
/// 峰值（sigma≈18 + 32% 压暗），收起最后一帧仍是峰值然后整个被抽掉，
/// 观感就是"一拖就糊死、末尾一下消失"。
library;

/// 蒙层峰值模糊半径（sigma）。
const double uiV2NowPlayingMaskSigma = 18;

/// 蒙层峰值压暗不透明度。
const double uiV2NowPlayingMaskScrimAlpha = 0.32;

/// 渐入结束点：v 从 0 涨到这里时达到峰值。
const double uiV2NowPlayingMaskFadeInEnd = 0.15;

/// 展开方向的淡出起点。
const double uiV2NowPlayingMaskFadeOutStart = 0.85;

/// 淡出跨度（从淡出起点到完全消失的进度差）。
const double uiV2NowPlayingMaskFadeOutSpan = 0.15;

/// 收起方向的峰值系数（相对展开峰值）。
const double uiV2NowPlayingMaskClosePeakScale = 0.6;

/// 收起方向的淡出起点，比展开更早，先于卡片落到底。
const double uiV2NowPlayingMaskCloseFadeOutStart = 0.55;

/// 平滑曲线（smoothstep）：把 0..1 压成两头软、中间陡。
double _uiV2MaskSmooth(double t) {
  final x = t.clamp(0.0, 1.0);
  return x * x * (3 - 2 * x);
}

/// 单条曲线的强度系数：渐入 × 淡出。
double _uiV2MaskWeight(double v, double fadeOutStart) {
  final fadeIn = _uiV2MaskSmooth(v / uiV2NowPlayingMaskFadeInEnd);
  final fadeOut =
      1 - _uiV2MaskSmooth((v - fadeOutStart) / uiV2NowPlayingMaskFadeOutSpan);
  return fadeIn * fadeOut;
}

/// 求 [v]（0=收起，1=全屏）处蒙层的强度。
///
/// [closeBlend]：0 = 展开方向，1 = 收起方向；中间值用于方向切换时的
/// 150ms 插值，避免松手回弹时强度从 18 一帧跳到 10.8。
({double sigma, double alpha}) uiV2NowPlayingMaskVisual(
  double v, {
  double closeBlend = 0,
}) {
  final open = _uiV2MaskWeight(v, uiV2NowPlayingMaskFadeOutStart);
  final close = _uiV2MaskWeight(v, uiV2NowPlayingMaskCloseFadeOutStart) *
      uiV2NowPlayingMaskClosePeakScale;
  final blend = closeBlend.clamp(0.0, 1.0);
  final k = open + (close - open) * blend;
  return (
    sigma: uiV2NowPlayingMaskSigma * k,
    alpha: uiV2NowPlayingMaskScrimAlpha * k,
  );
}

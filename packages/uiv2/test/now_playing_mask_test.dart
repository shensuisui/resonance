/// 播放页卡片上方蒙层（背景模糊 + 压暗）的强度口径。
///
/// 钉住三件事，都是用户实看后拍板的：
///   ① 起手必须渐入（原写法 v=0 就是满强度，一拖就糊死）；
///   ② 中段保持峰值，靠卡片吃掉区域来表达进度；
///   ③ 收起方向更弱、更早消失。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:uiv2/src/design/now_playing_mask.dart';

void main() {
  group('展开方向：0→15% 渐入、15%~85% 保持、85%→100% 淡出', () {
    test('v=0 时没有蒙层（不再一上来就满强度）', () {
      final m = uiV2NowPlayingMaskVisual(0);
      expect(m.sigma, 0);
      expect(m.alpha, 0);
    });

    test('渐入到一半约等于峰值一半', () {
      // smoothstep(0.5) = 0.5
      final m = uiV2NowPlayingMaskVisual(uiV2NowPlayingMaskFadeInEnd / 2);
      expect(m.sigma, closeTo(uiV2NowPlayingMaskSigma / 2, 1e-9));
    });

    test('到渐入终点即达峰值', () {
      final m = uiV2NowPlayingMaskVisual(uiV2NowPlayingMaskFadeInEnd);
      expect(m.sigma, closeTo(uiV2NowPlayingMaskSigma, 1e-9));
      expect(m.alpha, closeTo(uiV2NowPlayingMaskScrimAlpha, 1e-9));
    });

    test('中段保持峰值（300ms 长的展开里不会忽强忽弱）', () {
      for (final v in <double>[0.3, 0.5, 0.7, uiV2NowPlayingMaskFadeOutStart]) {
        expect(
          uiV2NowPlayingMaskVisual(v).sigma,
          closeTo(uiV2NowPlayingMaskSigma, 1e-9),
          reason: 'v=' + v.toString() + ' 应保持峰值',
        );
      }
    });

    test('尾部淡出到 0，不会在最后一帧整个抽掉', () {
      final half =
          uiV2NowPlayingMaskFadeOutStart + uiV2NowPlayingMaskFadeOutSpan / 2;
      expect(
        uiV2NowPlayingMaskVisual(half).sigma,
        closeTo(uiV2NowPlayingMaskSigma / 2, 1e-9),
      );
      expect(uiV2NowPlayingMaskVisual(1).sigma, 0);
      expect(uiV2NowPlayingMaskVisual(1).alpha, 0);
    });
  });

  group('收起方向：更弱、更早消失', () {
    test('同一进度下峰值只有 0.6 倍', () {
      final m = uiV2NowPlayingMaskVisual(0.5, closeBlend: 1);
      expect(
        m.sigma,
        closeTo(uiV2NowPlayingMaskSigma * uiV2NowPlayingMaskClosePeakScale, 1e-9),
      );
      expect(
        m.alpha,
        closeTo(
          uiV2NowPlayingMaskScrimAlpha * uiV2NowPlayingMaskClosePeakScale,
          1e-9,
        ),
      );
    });

    test('更早淡出：收起方向 v=0.7 已归零，展开方向仍是峰值', () {
      expect(uiV2NowPlayingMaskVisual(0.7, closeBlend: 1).sigma, 0);
      expect(
        uiV2NowPlayingMaskVisual(0.7).sigma,
        closeTo(uiV2NowPlayingMaskSigma, 1e-9),
      );
    });

    test('closeBlend 在两条曲线之间线性插值（方向切换的 150ms 过渡）', () {
      final m = uiV2NowPlayingMaskVisual(0.5, closeBlend: 0.5);
      final expected =
          (uiV2NowPlayingMaskSigma +
              uiV2NowPlayingMaskSigma * uiV2NowPlayingMaskClosePeakScale) /
              2;
      expect(m.sigma, closeTo(expected, 1e-9));
    });

    test('closeBlend 越界被钳制', () {
      expect(
        uiV2NowPlayingMaskVisual(0.5, closeBlend: 2).sigma,
        closeTo(uiV2NowPlayingMaskSigma * 0.6, 1e-9),
      );
      expect(
        uiV2NowPlayingMaskVisual(0.5, closeBlend: -1).sigma,
        closeTo(uiV2NowPlayingMaskSigma, 1e-9),
      );
    });
  });
}

/// 底部停靠区方案枚举与尺寸口径的单元测试。
///
/// 覆盖：持久化值解析、未知值回退、三种方案的高度/间距/左右留白/Toast 偏移。
import 'package:flutter_test/flutter_test.dart';
import 'package:uiv2/uiv2.dart';

void main() {
  group('UiV2DockStyle.fromStorage', () {
    test('已知持久化值按预期解析', () {
      expect(UiV2DockStyle.fromStorage('classic'), UiV2DockStyle.classic);
      expect(UiV2DockStyle.fromStorage('capsule'), UiV2DockStyle.capsule);
      expect(UiV2DockStyle.fromStorage('mini'), UiV2DockStyle.mini);
    });

    test('未知、空、null 均回退 classic（避免脏数据导致异常）', () {
      expect(UiV2DockStyle.fromStorage(null), UiV2DockStyle.classic);
      expect(UiV2DockStyle.fromStorage(''), UiV2DockStyle.classic);
      expect(UiV2DockStyle.fromStorage('unknown'), UiV2DockStyle.classic);
      expect(UiV2DockStyle.fromStorage('CAPSULE'), UiV2DockStyle.classic);
    });

    test('storageValue 与 fromStorage 互逆', () {
      for (final s in UiV2DockStyle.values) {
        expect(UiV2DockStyle.fromStorage(s.storageValue), s);
      }
    });
  });

  group('尺寸口径', () {
    test('播放条高度：经典 64 / 胶囊 55 / 迷你 45（对齐网易云参考）', () {
      expect(uiV2DockPlayerHeight(UiV2DockStyle.classic), 64);
      expect(uiV2DockPlayerHeight(UiV2DockStyle.capsule), 55);
      expect(uiV2DockPlayerHeight(UiV2DockStyle.mini), 45);
    });

    test('Tab 高度：经典 60 / 胶囊 82 / 迷你 54（对齐网易云参考）', () {
      expect(uiV2DockTabHeight(UiV2DockStyle.classic), 60);
      expect(uiV2DockTabHeight(UiV2DockStyle.capsule), 82);
      expect(uiV2DockTabHeight(UiV2DockStyle.mini), 54);
    });

    test('播放条与 Tab 间距：经典 0 / 胶囊 10 / 迷你 0（文字 Tab 贴条）', () {
      expect(uiV2DockGap(UiV2DockStyle.classic), 0);
      expect(uiV2DockGap(UiV2DockStyle.capsule), 10);
      expect(uiV2DockGap(UiV2DockStyle.mini), 0);
    });

    test('左右留白：仅经典贴边为 0，其余 15', () {
      expect(uiV2DockInsetX(UiV2DockStyle.classic), 0);
      expect(uiV2DockInsetX(UiV2DockStyle.capsule), 15);
      expect(uiV2DockInsetX(UiV2DockStyle.mini), 15);
    });

    test('Toast 偏移：经典保持旧口径 64+60/76；其它按 播放条+Tab+间距+安全区', () {
      expect(
        uiV2ToastBottomOffset(UiV2DockStyle.classic,
            wide: true, showTab: true, bottomInset: 0),
        64 + 60,
      );
      expect(
        uiV2ToastBottomOffset(UiV2DockStyle.classic,
            wide: false, showTab: true, bottomInset: 0),
        64 + 76,
      );
      // 胶囊：55 + 82 + 10 + 16 = 163
      expect(
        uiV2ToastBottomOffset(UiV2DockStyle.capsule,
            wide: false, showTab: true, bottomInset: 0),
        163,
      );
      // 迷你：45 + 54 + 0 + 16 = 115
      expect(
        uiV2ToastBottomOffset(UiV2DockStyle.mini,
            wide: false, showTab: true, bottomInset: 0),
        115,
      );
      // 无 Tab 时不加 Tab 与间距
      expect(
        uiV2ToastBottomOffset(UiV2DockStyle.capsule,
            wide: false, showTab: false, bottomInset: 0),
        55 + 16,
      );
    });
  });
}

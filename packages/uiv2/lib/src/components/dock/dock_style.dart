/**
 * 底部停靠区（Dock）方案枚举与尺寸口径。
 *
 * 三种方案共用同一份播放/导航状态，仅视觉与排布不同：
 *   * classic 经典通栏（项目现状）
 *   * capsule 胶囊悬浮（参考图一）
 *   * mini    迷你唱片（参考图二）
 */
library;

/// 底部停靠区方案。
enum UiV2DockStyle {
  /// 经典通栏：通栏播放条 + 通栏四图标 Tab。
  classic('经典通栏', 'classic'),

  /// 胶囊悬浮：悬浮胶囊播放条 + 悬浮圆角 Tab 卡。
  capsule('胶囊悬浮', 'capsule'),

  /// 迷你唱片：细迷你条（黑胶 + 圆环进度）+ 纯文字 Tab。
  mini('迷你唱片', 'mini');

  const UiV2DockStyle(this.label, this.storageValue);

  /// 中文名（设置页展示）。
  final String label;

  /// 持久化值（settings 表 dock_style）。
  final String storageValue;

  /// 从持久化值解析；未知/空值回退 [classic]。
  static UiV2DockStyle fromStorage(String? raw) => switch (raw) {
        'capsule' => UiV2DockStyle.capsule,
        'mini' => UiV2DockStyle.mini,
        _ => UiV2DockStyle.classic,
      };
}

/// 播放条高度（不含底部安全区）。
double uiV2DockPlayerHeight(UiV2DockStyle style) => switch (style) {
      UiV2DockStyle.classic => 64,
      UiV2DockStyle.capsule => 55,
      UiV2DockStyle.mini => 45,
    };

/// 播放条自身的圆角（克隆到播放页时的起始圆角）。
///
/// 胶囊条上圆角 22、迷你条 21、经典通栏 0：展开动画一开始卡片必须与
/// 真实播放条同形，否则第一帧会看到圆角跳变。
double uiV2DockBarRadius(UiV2DockStyle style) => switch (style) {
      UiV2DockStyle.classic => 0,
      UiV2DockStyle.capsule => 22,
      UiV2DockStyle.mini => 22.5,
    };

/// 底部蒙层：Tab 底色向上渐隐的高度（播放条顶边以上）。
///
/// 迷你方案在播放条四周加一层「Tab 底色 → 透明」的竖向渐变，避免列表内容
/// 从播放条两侧或上方透出；经典/胶囊方案暂不启用。
double uiV2DockScrimHeight(UiV2DockStyle style) => switch (style) {
      UiV2DockStyle.classic => 0,
      UiV2DockStyle.capsule => 0,
      UiV2DockStyle.mini => 32,
    };

/// Tab 区高度（不含底部安全区）。
double uiV2DockTabHeight(UiV2DockStyle style) => switch (style) {
      UiV2DockStyle.classic => 60,
      UiV2DockStyle.capsule => 82,
      UiV2DockStyle.mini => 54,
    };

/// 播放条与 Tab 之间的间距。
double uiV2DockGap(UiV2DockStyle style) => switch (style) {
      UiV2DockStyle.classic => 0,
      UiV2DockStyle.capsule => 10,
      UiV2DockStyle.mini => 0,
    };

/// 停靠区左右留白（经典通栏贴边为 0）。
double uiV2DockInsetX(UiV2DockStyle style) =>
    style == UiV2DockStyle.classic ? 0 : 15;

/// Toast 距底偏移：避开播放条与 Tab。
double uiV2ToastBottomOffset(
  UiV2DockStyle style, {
  required bool wide,
  required bool showTab,
  required double bottomInset,
}) {
  // 经典通栏保持原值，避免设置项以外的地方观感变化。
  if (style == UiV2DockStyle.classic) return 64 + (wide ? 60 : 76);
  final h = uiV2DockPlayerHeight(style) +
      (showTab ? uiV2DockTabHeight(style) + uiV2DockGap(style) : 0) +
      bottomInset;
  return h + 16;
}

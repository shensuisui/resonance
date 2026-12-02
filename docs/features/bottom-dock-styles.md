# 底部停靠区三方案与组件化（Dock Styles）

> 状态：**方案待审**
> 更新：2026-11-29
> 关联：\`packages/uiv2/lib/src/components/player_bar.dart\`、\`shell_parts.dart\`（UiV2TabBar）、\`pages/app_shell.dart\`、\`pages/settings_page.dart\`、\`providers/providers.dart\`

## 1. 目标

把「底部播放条 + 底部 Tab」从写死的一套，改成 **三种可切换、可真实渲染预览** 的组件方案：

| 方案 | 枚举 | 来源 | 一句话 |
|---|---|---|---|
| A 经典通栏 | \`classic\` | 项目现状 | 通栏毛玻璃播放条 + 通栏四图标 Tab |
| B 胶囊悬浮 | \`capsule\` | 参考图一 | 悬浮胶囊播放条 + 悬浮圆角 Tab 卡 |
| C 迷你唱片 | \`mini\` | 参考图二 | 细迷你条（黑胶 + 圆环进度）+ 纯文字 Tab |

约束：三种方案共用同一份播放/导航状态；设置页切换时用 **真实组件** 渲染预览；启动从 settings 表恢复。

## 2. 区域与零件命名（统一口径）

> 用户描述效果时使用这些词，不再用像素档位/编号。

\`\`\`
底部停靠区 Dock
├─ 播放条 PlayerBar
│   ├─ 封面 Cover
│   ├─ 曲名 Title / 艺人 Artist
│   ├─ 传输组 Transport（上一曲 Prev · 播放 Play · 下一曲 Next）
│   ├─ 细进度 MiniProgress（仅 A）
│   ├─ 收藏 Heart（仅 A）
│   └─ 工具组 Tools（音量/下载/队列/展开，仅 A 宽屏）
│   └─ 黑胶唱片 VinylDisc（仅 C）
│   └─ 进度环 ProgressRing（仅 C）
│   └─ 队列按钮 QueueButton（仅 C）
└─ 底部导航 TabBar
    ├─ Tab 项 TabItem（图标 Icon + 文字 Label）
    └─ 选中高亮 SelectedPill
\`\`\`

## 3. 三种方案规格（CSS 逻辑像素 @ 360 宽，均来自参考图实测）

### A · classic（现状，不改视觉）
- 播放条：通栏、高 **64**、上边框 + 背景模糊；封面 46；标题 14 / 艺人 12；传输键 38/40/38；顶部 2px 细进度。
- TabBar：通栏、高 **60**、上边框 + 背景模糊；4 项（首页/搜索/音乐库/我的）；图标 22 + 文字 11；选中 \`accentSoft\` 圆角 12。
- 安全区：由 TabBar 统一消费（\`applyBottomSafeArea=false\`）。

### B · capsule（参考图一）
- Dock 左右留白 **15**；播放条与 Tab 卡间距 **10**。
- 播放条：高 **55**、圆角 **上22 / 下6**；封面 **43**（圆形）；标题 **12** / 艺人 **10**；传输三键 **33×3**（图标 **16**，上一曲/下一曲为深色圆底 14% 黑，播放为实心强调色）。
- Tab 卡：高 **82**、圆角 **上8 / 下24**；4 项；图标 **16** + 文字 **12**；选中 \`SelectedPill\` **51×29**（只包图标），文字在下方独立着色。
- 安全区：由 Dock 底部 padding 统一消费。

### C · mini（参考图二）
- Dock 左右留白 **15**；播放条与文字 Tab 间距 **0**（条直接压在 Tab 区顶部）。
- 播放条：高 **45**、四角统一圆角 **22.5**（胶囊形，对齐网易云参考）；**背景不透明**（surface2）、**无描边**（靠底色与阴影区分边界）；左侧 **VinylDisc 44**（奶白标 **29**，黑胶环 **7.5**，贴左缘无间距）；中间 **「歌手 - 歌曲名」单行**，字号 **13**，超宽时循环滚动、左右各约 6% 渐隐；右侧间距 **12** 后接 **ProgressRing 23.5 / 线宽 1.6 / 三角 7** + **QueueButton 17**，两按钮间距 **20**，右侧留白 **20**。
- 底部蒙层：播放条与 Tab 背后铺一层 **Tab 底色（surface）→ 透明** 的竖向渐变，从**播放条顶边以上 32** 处开始渐隐、向下到不透明，避免列表内容从播放条两侧/上方透出；随播放条一起淡出。一级页（有 Tab）与二级页（无 Tab）均启用。
- 文字 Tab：高 **54**、4 项（首页/搜索/音乐库/我的），字号 **15**（顶 18 / 底 13 留白，文字中偏下）；选中 **白 + 700**，未选中 \`textMute\`；无卡片、无图标。
- 安全区：由 Dock 底部 padding 统一消费。

## 4. 组件化设计

### 4.1 目录

\`\`\`
packages/uiv2/lib/src/components/dock/
├─ dock_style.dart          # 枚举 + 文案 + 解析
├─ bottom_dock.dart          # 统一入口，按 style 组装 + 安全区/间距
├─ player_bar_classic.dart   # 现 player_bar.dart 的 UiV2PlayerBar（移动原文件/重命名）
├─ player_bar_capsule.dart
├─ player_bar_mini.dart
├─ tab_bar_classic.dart      # 现 shell_parts.dart 的 UiV2TabBar
├─ tab_bar_capsule.dart
├─ tab_bar_text.dart
└─ dock_preview.dart         # 设置页用的真实渲染预览容器
\`\`\`

> 为兼容既有调用点，\`player_bar.dart\` / \`shell_parts.dart\` 继续 re-export 经典实现（\`UiV2PlayerBar\` / \`UiV2TabBar\` 名称不变）。

### 4.2 枚举与状态

\`\`\`dart
enum UiV2DockStyle { classic, capsule, mini }
// 持久化值：'classic' | 'capsule' | 'mini'
\`\`\`

\`\`\`dart
class DockStyleNotifier extends Notifier<UiV2DockStyle> {
  static const String key = 'dock_style';
  @override UiV2DockStyle build() { load(); return UiV2DockStyle.classic; }
  Future<void> load() async { /* settingsDao.get(key) */ }
  Future<void> setStyle(UiV2DockStyle style) async { state = style; /* settingsDao.set */ }
}
final dockStyleProvider = NotifierProvider<DockStyleNotifier, UiV2DockStyle>(DockStyleNotifier.new);
\`\`\`

### 4.3 统一入口

\`\`\`dart
class UiV2BottomDock extends ConsumerWidget {
  final UiV2DockStyle style;
  final bool wide;    // ≥768 仍走 classic（见未决 1）
  final bool tablet;
  // 内部：按 style 选 PlayerBar + TabBar，统一处理：
  //   - 播放页展开时的淡出/下移（nowPlayingFlowProvider）
  //   - 底部安全区归属
  //   - Dock 间距/左右留白
}
\`\`\`

外壳 \`app_shell.dart\` 改为：

\`\`\`dart
UiV2BottomDock(
  style: ref.watch(dockStyleProvider),
  wide: wide,
  tablet: tablet,
)
\`\`\`

### 4.4 设置页真实预览

- 「外观」分区新增一行 **底部栏样式**：\`UiV2Segmented\`（经典通栏 / 胶囊悬浮 / 迷你唱片）。
- 行下方新增 **真实渲染预览**：\`UiV2DockPreview(style: ...)\`
  - 容器：宽 360（窄屏按可用宽度等比缩放）、高 230、\`ClipRect\` 裁掉顶部，只露出 Dock 区域；
  - 内部 **直接渲染真实 \`PlayerBar + TabBar\`**（真实令牌/字体/图标/交互），只读播放状态；
  - 无曲目时展示空态文案（与真实播放条一致），不伪造数据；
  - 切换分段控件即时重建，无需离开设置页。
- 点击预览可打开全屏预览页（同一组真实组件，尺寸更大），便于核对细节。

## 5. 测试计划

| 测试 | 内容 |
|---|---|
| \`dock_style_test.dart\` | 枚举解析/回退、默认 classic、持久化写入（fake SettingsDao） |
| \`bottom_dock_test.dart\` | 三种 style 分别渲染出对应 key（\`dock_classic\` / \`dock_capsule\` / \`dock_mini\`）；切换即时重建 |
| \`dock_preview_test.dart\` | 预览在 360×230 下无溢出；三种 style 都能渲染 |
| 既有回归 | 保留 \`transport_prev/play/next\`、\`player_queue\`、\`player_expand\`、\`nav_*\`、Tab 的 \`ValueKey\`；\`dart analyze\` + \`dart tool/test_all.dart\` 全绿 |

## 6. 分阶段提交

1. \`feat(uiv2): 抽出 DockStyle + 三种播放条/TabBar 组件\`
2. \`feat(uiv2): 底部停靠区统一入口并接入外壳\`
3. \`feat(uiv2): 设置页底部栏样式切换 + 真实渲染预览\`
4. \`test(uiv2): 三方案切换与预览测试\`
5. \`docs: 补齐方案与预览截图\`

每阶段独立 analyze + 测试，提交信息写根因与验证证据。

## 7. 风险与边界

- **驱动/测试 key**：既有用例与 Flutter Driver 依赖 \`transport_*\` 等 key，三种变体必须复用同名 key，否则断测。
- **播放页 morph**：经典方案用 \`_barKey\` 取矩形做过渡；B/C 必须挂同一个 \`nowPlayingFlowProvider\`，否则展开动画跳变。
- **安全区归属**：三方案底部留白不同，统一由 Dock 计算，避免 Tab 与播放条重复吃 inset。
- **窄屏热区**：C 的文字 Tab 无图标，热区需 ≥44 高。
- **预览不是缩略图**：设置页预览必须是真实 widget（不走图片/HTML），否则与实机观感不一致。
- **宽屏**：暂不切换（见未决 1），宽屏侧栏布局不受影响。

## 8. 未决（需拍板）

1. 宽屏（≥768）是否也支持三方案，还是仅窄屏切换（推荐：仅窄屏，宽屏保持 classic）。
2. 方案中文名是否采用「经典通栏 / 胶囊悬浮 / 迷你唱片」。
3. 默认方案是否保持 classic（推荐：保持，零行为变化）。
4. 设置页预览形式：内嵌 360×230 裁剪（推荐）还是整页预览。

## 9. 实现记录（已落地）

> 本节记录相对「第 8 节未决」的最终拍板与落地情况（2026-11-29）。

### 9.1 拍板结论
- 仅窄屏（<768）可切换三方案；宽屏（≥768）固定经典通栏。
- 名称：**经典通栏 classic / 胶囊悬浮 capsule / 迷你唱片 mini**；默认 classic。
- 设置页内嵌「缩小、无点击、含播放条 + Tab」的真实组件预览（非整页）。

### 9.2 关键实现点
- 悬浮布局：窄屏三方案（含经典）**统一 Stack**——`Positioned.fill(内容)` + `Positioned(bottom:0, Dock)`，Dock 盖在内容之上；`PageShell` 按当前方案高度预留底部滚动余量（不闪烁、不遮挡尾部）。宽屏仍 `Column`（侧栏 + 经典通栏）。
- 状态：`dockStyleProvider`（`DockStyleNotifier`，settings 键 `dock_style`，默认 classic）。
- 组件目录：`packages/uiv2/lib/src/components/dock/`（classic 复用既有 PlayerBar/TabBar；capsule/mini 各自实现；`UiV2BottomDock` 分派；`UiV2DockPreview` 供设置页与调试）。
- 迷你唱片「VinylDisc」：**黑环 39 + 内嵌专辑封面 26**；无当前曲目时显示 14 号音符占位（与其它方案封面占位一致）。
- 入口：`app_shell.dart` 用 `floatingDock = !wide` 决定 Stack/Column。

### 9.3 验证证据
- `dart analyze`（`packages/uiv2` 与 `resonance_app`）均 **0 error**。
- Windows 真机（`release_check/run_app.ps1`）三方案真实组件截图；窄屏胶囊方案实测 Dock 浮于首页内容之上（内容滚到胶囊下方）。
- 临时调试（窗口尺寸覆盖、DOCK_STYLE/DOCK_PREVIEW 开关、临时预览入口）均已还原、删除，无残留。

### 9.4 待办
- 单元/组件测试（持久化 `dockStyleProvider`、三方案渲染 key 存在）；全量 `dart tool/test_all.dart`；分批提交。


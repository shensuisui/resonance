# 路由转场（iOS 27 卡片推入 + 大屏淡入）

> 状态：移动端卡片推入/拖拽返回、大屏淡入与断点分派已实现；侧边/表单/paged sheet 待接入。
> 关联：[routing-navigation](routing-navigation.md)。

## 1. 移动端（窄屏 < 768dp）：卡片推入 + 全屏拖拽返回

- 路由：`CardPage<T>` → `CardPageRoute<T>`（`packages/uiv2/lib/src/route/card_page.dart`）。
- **统一位移层**：`UiV2CardTransition` + `CardCoveredTransitionMixin`（`packages/uiv2/lib/src/route/card_transition.dart`）。二级页 `cardTransitionSelfEnabled=true`（自身推入 + 被覆盖位移）；一级页 `RootPageRoute` 为 false（只做被覆盖位移）。修复此前「我的 → 设置」时被覆盖一级页完全不动（实测 A 位移 0px）的缺陷。
- **弹簧模拟首帧判定**：`ArrivingSimulation.isDone(0)` 曾因起点值 0 命中 `v<=0` 而返回 true；Ticker 首帧恰好以 `elapsed=0` 回调，控制器会当帧判定动画完成、位移整段消失。已在 `motion.dart` 对 `time<=0` 直接返回 false，并加单测。
- 弹簧：`pushSpring` 300ms 临界阻尼，初速 9；时长由 `settlingTimeOf` 求出（本机 3.47 库解 449ms，规格估算 459ms）。
- 新页位移 `dx=(1-progress-overdrag)*width`，对齐物理像素；被覆盖页 `-0.3*width*secondary` + 10% 黑遮罩；超椭圆裁剪（`RSuperellipse` + `MediaQuery.displayCornerRadiiOf`）。
- 前缘阴影：4% 黑、sigma 12、stops [0,1/6,1/3,1/2,2/3,1]，仅入场绘制。
- 拖拽：任意位置 30px 起手；`popReach=0.4665`、`popLead=0.35`、flick 1.5→4.25×；反向橡皮筋 0.55/0.5；`navigator.didStartUserGesture` 配对；焦点归还。
- 停稳后清空 transform/clip 图层句柄；`offstage` 覆写为空，避免 HeroController 钉住首帧。
- **不透明底色**：Card/Fade/Root 路由统一包 `RouteSurface`（主题 bg），修复过渡中透出上一页；带单测。
- **拖拽 pop 的 URL**：走壳层 `dragBackPopOverride → NavNotifier.back()`，URL 与混合历史一致；带单测（/profile/settings → /home）。

## 2. 大屏（≥768dp）：原地淡入

- 路由：`FadePage<T>` → `FadePageRoute<T>`，200ms 线性 `FadeTransition`；被覆盖页**完全不动**（不读 secondaryAnimation），无位移/缩放/遮罩。
- 断点分派：`pageFor(context: ...)` 窄屏 CardPage、宽屏 FadePage；错误页同源，不混 MaterialPage。
- tab：仍为 `NoTransitionPage/RootPage`（RootPage 零时长），切 tab 即时。

## 3. 实测

- 验证：widget 集成测试（800×600 画布）Root A.x 392.9→152.9（-240px=30%×800），B 同时连续滑入；真机 411dp 运行时探针显示 RootPageRoute 的 `secondaryAnimation` 0→1，A 的 `coveredDx` 最终 ≈ -123px（30%×411）。修复前同路径 A 实测 0px。左→右拖拽可返回。
- 模拟器切 1600×1000（桌面形态）：设置页淡入，底层“我的”页全程不动。

## 4. 待实现（大屏 sheet）

- ✅ `SideSheetRoute`（300/200ms，0.4 视口宽夹 360–560，右侧平移，遮罩同步）——已实现，未替换现有 showUiV2Sheet。
- ✅ `FormSheetRoute`（404ms，1.2→1 缩放 + 淡入，遮罩同弹簧）——已实现，未接入具体表单。
- ⏳ `PagedSheetRoute`（sheet 内二级页复用 CardPageRoute + 尺寸动画）——待实现。
- ⏳ 现有 `showUiV2Sheet` 宽屏路径接入侧边 sheet（需先出视觉预览）；表格/设置表单逐个迁移。
- ⏳ 跨断点掉落重开（桌面 push 后缩窗到 <600 的重放）——待实现。

## 5. 顶栏下沉（手机）

- 手机顶栏从 `app_shell` 移到页面层：`UiV2MobilePageChrome` 包住窄屏路由页，顶栏随页面一起做转场（AppBar 不再瞬换）。
- 按页配置：`kPageHeadRoutes` 的页面（home/search/library/liked/local/recent/downloads/playlist/playlists/sources/subs/logs/settings）已有 PageHead 大标题 → 顶栏 `showTitle=false`，消除双标题；无 PageHead 的页面（如 folder/个人页）顶栏显示标题兜底。宽屏不渲染顶栏，保持页面自带大标题。
- 逐页 before/after（手机 9 页 + 大屏 9 页）像素 diff：大屏 meanAbsDiff 0.00–0.01（仅时钟），手机 0.05–0.53（仅顶栏标题区域），无布局位移。证据：`.dsh/tmp/evidence/compare_mobile.png`、`compare_wide.png`。

## 6. liked/local：手机二级页、桌面分支

- 窄屏 `nav.go('liked'|'local')` 走 `/profile/liked`、`/library/local`（CardPage 卡片推入+混合返回）；宽屏仍走 `/liked`、`/local` 分支根（RootPage，侧栏保活）。
- 位置由 `locationFor(name, param, wide)` 选择；`layoutWideProvider` 由壳工程帧后写入；`navEntryFromUri` 兼容移动路径别名。
- 测试：手机 liked/local 路由类型为 `CardPageRoute`、宽屏为 `RootPageRoute`；before/after 像素 diff 手机 0.06/0.07、大屏 0.01/0.01（页面内容无变化）。

## 7. 播放条 → 播放页手势 morph（视觉版）

- 新增 `NowPlayingFlow`（AnimationController 0..1）：点击、播放条上滑、播放页下滑共用同一进度，可跟手、可撤回。
- Overlay 分四层统一由同一个 `v` 驱动：
  1. **背景**：卡片上方 `BackdropFilter` 实时模糊 + 压暗，背后 shell 仍活着。强度口径集中在 `design/now_playing_mask.dart`：展开方向 0→15% 渐入到峰值（sigma 18 / 压暗 32%），15%~85% 保持，85%→100% 淡出；收起方向峰值 ×0.6，且从 55% 起就淡出（55%~70% 归零）。方向切换（拖到一半松手回弹）用 150ms 插值，避免强度从 18 一帧跳到 10.8；
  2. **卡片**：`top=bar.top*(1-v)`、`bottom=bar.bottom+(screenH-bar.bottom)*v`、圆角 `28*(1-v)`，只长高不拉伸内容；
  3. **内容**：按最终尺寸布局、顶部对齐裁切（OverflowBox），不再 `FittedBox` 整页缩放；数据已就绪时随 `v` 淡入，未就绪显示骨架；
  4. **底部 Tab**：`Transform.translate(0, v*(tabBarHeight+bottomInset))` 跟进度下移（`_PushedTabBar`）。
- 松手用 `SpringSimulation` 承接手指速度（上滑正向、下滑反向），不再固定曲线“断一下”；弹簧 `stiffness` 300。
- 收回按钮/无速度 close 用 `d3=300ms`，展开仍 `d4=400ms`。
- **播放条克隆层**：Overlay 内复用 `UiV2PlayerBar(clone: true)`（无手势、无验证面板）贴卡片顶部；0–10% 完整显示，10–35% 淡出；播放页同窗口 10–35% 淡入，且 **z 序在克隆层之上**（页面盖住播放条）；原播放条由 `_FadingPlayerBar` 同步淡出。
- **背景模糊区域**：只模糊卡片上方（`height = top + topRadius`），且 `BackdropFilter` 必须包 `ClipRect`（滤镜层不会按 Positioned 高度自动裁切，否则会糊到底部 Tab）；底部 Tab 与系统导航栏保持清晰，系统栏本来不在 Flutter 内。
- **圆角**：只做上圆角，0–18% 从 0 到 28，18–82% 保持 28，82–100% 收到 0；底部直角。

- **Stack 子节点必须固定**：背景 blur 层不能在 `v=1→0.99` 时用 `if (v<1)` 条件插入，否则卡片（含手势层）按位置被重建，首次拖动会被中断、停在 ~0.997（实测日志：第一次只有 START+1 个 UPDATE，无 END/CANCEL；第二次从 0.997 开始正常）。改为背景/卡片/骨架始终占位（骨架用透明度/IgnorePointer，加 ValueKey），并补 `onVerticalDragCancel`。回归测试：从 v=1 一次拖动必须持续跟手。
- 关闭判定与打开分离：从播放页下拉的行程按 `screenHeight*0.6` 计，进度 >0.85 或向下速度 >200 即关闭；不再要拉过半屏。
- 验证：widget 测试覆盖首次拖动；AppBar 转场另见第 8 节。

## 8. 页面顶栏身份冻结与标题策略（手机）

- `UiV2MobilePageChrome` 不再读 `navProvider.current`，而是由 `app_router._withMobileChrome(context,state,child)` 传入本页 `routeName/routeParam`：push 转场中新旧页各用各的 showBack/title，离场页不会冒出目标页的返回键/空标题。
- 标题策略：手机顶栏统一显示标题；`PageHead` 在窄屏隐藏大标题、只保留副标题/操作，避免双标题（桌面仍显示完整 PageHead）。首页问候语这类“内容性标题”用 `keepTitleOnMobile: true` 保留。
- 回归测试：push 到设置页的转场中间，旧“我的”顶栏 `showBack == false` 且标题仍为“我的”。

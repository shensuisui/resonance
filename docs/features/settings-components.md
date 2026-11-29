# 设置组件：分组容器与三处插槽（Settings Components）

> 状态：**已实现（第一批：settings_page 8 组 + 底部栏；真机回归通过）**
> 更新：2026-11-29
> 关联：`packages/uiv2/lib/src/components/setting_group.dart`（`UiV2SettingGroup` / `UiV2Note` / `UiV2DividerMode`）、`packages/uiv2/lib/src/components/surfaces.dart`（`UiV2ListRow` / `UiV2Segmented` / `UiV2ScanStatus`）、`pages/settings_page.dart`、`pages/profile_page.dart`、`components/sync_section.dart`、`components/dock/dock_preview.dart`
> 预览取证：`.dsh/tmp/slot1.png`、`.dsh/tmp/slot2.png`（Android 模拟器，真实组件 + 真实令牌）

## 1. 目标

给设置页的「组」补一个**组级尾部插槽**，并把**分隔线的所有权从行收回到组**，使「说明 + 状态块 + 按钮」「行 + 自定义预览块」这类组合不必每处手拼 `UiV2Panel(padding: zero) + Column + 手工 Padding`。

已拍板的口径：

| 决策 | 结论 |
|---|---|
| 插槽粒度 | **B**：组级 `footer` + 行级 `trailing` / `below`（行级已存在，不新造 `body`） |
| `footer` 上方分隔线 | 默认**不画**，需要时 `footerDivider: true` |
| 本地音乐说明区 | 两行式（上行「扫描目录」，下行路径） |
| 色卡换行 | 圆点缩到 **36px**，一行 8 个（8×36 + 7×8 = 344 ≤ 360 内宽） |

## 2. 现状盘点（量化证据）

盘点命令：`rg -c "divider: false" packages/uiv2/lib/src`、`rg -c "padding: EdgeInsets.zero"`。

| 症状 | 总量 | 分布 | 后果 |
|---|---|---|---|
| 行自己收尾不画线（`divider: false`） | **19 处** | `settings_page` 9、`profile_page` 4、`sync_section` 2、`library_page` / `backup_flow` / `sources_page` 各 1 | 漏传一行就断线（下载设置组现状即整组无线） |
| 手拼分组面板（`UiV2Panel(padding: EdgeInsets.zero)`） | **18 处** | `settings_page` 7、`profile_page` 5、`sync_section` 2，其余 6 个页面各 1 | 每个「行 + 自定义尾块」都要手写 `Column` 与 `Padding(16,0,16,16)`，间距各写各的 |

三个已存在的真实调用方（都是同一缺口的**手工版**）：

1. **本地音乐**（`settings_page.dart:195-256`）：说明两行 + `UiV2ScanStatus` + 双按钮，全是裸 `Column`。
2. **底部栏**（`settings_page.dart:87-125`）：`UiV2ListRow(trailing/below: seg)` + 手写 `Padding(EdgeInsets.fromLTRB(16, 0, 16, 16))` 塞 `UiV2DockPreview`。
3. **云同步**（`sync_section.dart`）：行 + 尾部的状态/按钮块。

> 行级插槽**已经具备**：`UiV2ListRow` 的 `leading` / `trailing` / `below` 都是 `Widget?`（`surfaces.dart:588 / 591 / 597`），本次不新增行级 API。

## 3. 区域与零件命名（统一口径）

> 后续讨论一律用这些词，不再用像素档位或编号。

```
设置组 SettingGroup
├─ 行区 Rows
│   ├─ 值行 ValueRow（label + hint，如「扫描目录 / D:\Music」）
│   ├─ 说明段 NoteRow（无点击，纯说明文字）
│   └─ 自定义行 CustomRow（trailing / below 塞任意控件）
├─ 组尾区 Footer（本次新增的插槽）
├─ 分隔线 Divider（auto / always / none 三档，由组统一下发）
└─ 组外标题 SectionTitle（沿用 UiV2Section）
```

## 4. 设计

### 4.1 新增 `UiV2SettingGroup`

```dart
/// 分隔线档位。
enum UiV2DividerMode {
  /// 相邻行之间画，最后一行之后不画（绝大多数组）。
  auto,
  /// 每行之后都画，含最后一行（与下方内容需要视觉分隔时）。
  always,
  /// 整组不画（纯内容组）。
  none,
}

/// 设置组：行列表 + 分隔线 + 组尾自由插槽。
class UiV2SettingGroup extends StatelessWidget {
  const UiV2SettingGroup({
    super.key,
    this.rows = const <Widget>[],
    this.footer,
    this.divider = UiV2DividerMode.auto,
    this.footerDivider = false,
  });

  final List<Widget> rows;          // 行统一传 divider: false，线由组画
  final Widget? footer;             // 组尾插槽：状态块 / 按钮组 / 进度条 / 预览块
  final UiV2DividerMode divider;    // 行间线档位
  final bool footerDivider;         // footer 上方是否加线（默认不加）
  final EdgeInsetsGeometry footerPadding; // 默认 fromLTRB(16, 0, 16, 16)
}
```

渲染规则：

- `rows` 逐个渲染，相邻之间按 `divider` 档位插 1px `t.line`；线是整宽的（和 `UiV2ListRow` 自己的 `divider` 视觉一致）。
- **说明段 `UiV2Note`** 与相邻行之间不画线：它是对上一行的补充说明，画线会读成两行不同设置。
- `footer != null` 时，在最后一行之后接 `Padding(fromLTRB(s4, 0, s4, s4))` 包住 footer（上方间距由行自带的下内边距承担，与现状底部栏的 `Padding(16,0,16,16)` 一致）；`footerDivider` 为真时先插线。
- footer 为 `null` 时组与现在的 `UiV2Panel` 完全一致（纯行列表）。

### 4.2 三类插槽矩阵

| 粒度 | 插槽 | 用于 | 实例 |
|---|---|---|---|
| 组级 | `UiV2SettingGroup.footer` | 只属于本组的尾巴，**非按钮也能放** | 本地音乐（状态块+双按钮）、底部栏（dock 预览）、缓存（进度条+按钮） |
| 行级 | `UiV2ListRow.trailing` / `.below` | 一行内的自定义控件 | 版本号文本、右箭头、分段控件、色卡网格 |
| 整块 | `UiV2Panel(child: …)` | 无法拆成行的自定义区 | 均衡器、多滑块 |

新设置类型先按这三层落位，落不进去才新增组件——不再「一种设置一个 SXxx」。

### 4.3 分隔线三档与迁移映射

现有 19 处 `divider: false` 分两种意图，迁移时**不能一刀切删掉**：

| 现状写法 | 意图 | 迁移后 |
|---|---|---|
| 组内最后一行的 `divider: false` | 末行收尾不画 | 删掉该参数，组用 `divider: auto` |
| 组内**每一行**都是 `divider: false` | 整组根本不画线 | 组用 `divider: none` |

判定方法：看该组是否有任意一行用默认 `divider: true`。有 → `auto`；全 `false` → 人工确认是否 `none`。

`UiV2ListRow.divider` 保留为兼容参数（未包进组时仍生效），新代码不传。

### 4.4 兼容与边界

- 不改 `UiV2ListRow` 的现有构造参数与默认值，老调用点行为不变。
- `UiV2SettingGroup` 不持有状态、不读 Provider；只是布局容器。
- footer 内多个子项之间的纵向间距由调用方决定（本地音乐用 `SizedBox(height: UiV2Spacing.s3)`），组不猜。
- 极端情况：`rows` 为空且 `footer` 非空 → 只渲染 footer（允许，缓存组可能只有尾块）。

## 5. 本地音乐落地（前后对照）

**现状**（`settings_page.dart:195-256`，节选）：

```dart
UiV2Panel(
  padding: const EdgeInsets.all(UiV2Spacing.s4),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('扫描目录：$scanDirText', style: UiV2Text.bodyDim.copyWith(color: t.textDim)),
      const SizedBox(height: UiV2Spacing.s2),
      Text('已扫描 $localCount 首 · 支持 mp3 / flac / …', style: UiV2Text.hint.copyWith(color: t.textDim)),
      const SizedBox(height: UiV2Spacing.s3),
      UiV2ScanStatus(lines: [...]),
      const SizedBox(height: UiV2Spacing.s3),
      Row(children: [Expanded(换目录), SizedBox(s2), Expanded(开始扫描)]),
    ],
  ),
)
```

**迁移后**：

```dart
UiV2SettingGroup(
  rows: [
    UiV2ListRow(label: '扫描目录', hint: scanDirText),
    UiV2Note('已扫描 $localCount 首 · 支持 mp3 / flac / aac / wav / m4a / ogg / opus，同名 .lrc 会一起读取。'),
  ],
  footer: Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      UiV2ScanStatus(lines: [...]),
      const SizedBox(height: UiV2Spacing.s3),
      Row(children: [
        Expanded(child: 换个目录),
        const SizedBox(width: UiV2Spacing.s2),
        Expanded(child: 开始扫描),
      ]),
    ],
  ),
)
```

新增的 `UiV2Note` 只是一个「带行内边距的说明文字块」，用于组内的纯说明段（不是可点行）。按钮组继续用 `Row + Expanded`，不新增 `UiV2ButtonRow`（避免为了两处按钮过度抽象）。

**底部栏**同理，删掉手写 `Padding(fromLTRB(16, 0, 16, 16))`，改由 `footer` 承担：

```dart
UiV2SettingGroup(
  rows: [UiV2ListRow(label: '固定栏样式', hint: '窄屏三方案可切换；宽屏固定经典通栏',
                     trailing: narrow ? null : seg, below: narrow ? seg : null, divider: false)],
  footer: UiV2DockPreview(style: ref.watch(dockStyleProvider)),
)
```

## 6. 迁移范围与批次

| 批次 | 范围 | 说明 |
|---|---|---|
| 一 | `settings_page.dart` 9 处 `divider: false` + 底部栏组 | 同时覆盖外观/播放/下载设置/数据备份/数据/关于 |
| 二 | `profile_page` 4、`sync_section` 2 | 同类手拼，但先不动，避免一次提交跨页面 |
| 三 | `library_page` / `backup_flow` / `sources_page` 各 1 | 视第一批结果再评估 |

每批独立提交；先 `dart analyze` + 全量测试（`dart tool/test_all.dart`）通过再提交。

## 7. 验收

1. **视觉回归**：外观 / 播放 / 车载歌词 / 本地音乐 / 下载设置 五组，改前后截图逐组比对（已产出 `.dsh/tmp/cmp_*.png` 基线）。
2. **分隔线清单**：逐组核对「行间有线、末行无线、footer 上方无线（除显式 `footerDivider: true`）」。
3. **静态检查**：`packages/uiv2` 内 `divider: false` 数量在第一批后应从 9 降到 0（仅保留 `UiV2SettingGroup` 内部实现）。
4. **测试**：新增 `test/settings_group_test.dart` 覆盖三档 divider、footer 有无、空 rows。

## 8. 未决事项

- 无。色卡 36px 与 footer 默认无线已定；若实现中发现第三方组的 `none` 判定有歧义，会在该组单独标注。

## 9. 变更记录

| 日期 | 变更 |
|---|---|
| 2026-11-29 | 初稿：三处插槽、divider 三档、迁移批次、本地音乐与底部栏落地写法 |
| 2026-11-29 | 落地第一批：新增 `setting_group.dart`、`settings_page.dart` 8 组改用 `UiV2SettingGroup`、`settings_group_test.dart` 8 例；真机（emulator-5554）改造前后对照见 `.dsh/tmp/before_*.png` / `after_*.png`，除「下载设置组内补回分隔线」「本地音乐改两行式 SValue+Note」外与旧版视觉一致 |
